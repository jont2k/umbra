-- World orchestration: darkness, bullets, enemies, boss, pickups, shrines, netcode, rendering.
-- Authority model: the host (or the single player) simulates enemies, the boss, the darkness,
-- enemy projectiles, pickups and everyone's HP. Each machine simulates its own player's movement.
local U = require "src.util"
local D = require "src.data"
local Level = require "src.level"
local Player = require "src.player"
local E = require "src.enemies"
local Boss = require "src.boss"

local Game = {}
Game.__index = Game
local SW, SH = 1280, 720

function Game.new(o)
  local g = setmetatable({}, Game)
  g.seed = o.seed
  g.stage = o.startStage or 1
  g.level = Level.generate(o.seed + g.stage * 7919, g.stage)
  g.isHost = o.isHost
  g.net = o.net
  g.multiplayer = #o.ids > 1 or o.net ~= nil
  g.localId = o.localId
  g.players, g.playerList = {}, {}
  for i, id in ipairs(o.ids) do g:addPlayer(id, i) end
  g.me = g.players[g.localId]
  g.bullets, g.eshots, g.enemies, g.fxList = {}, {}, {}, {}
  g.enemyById = {}
  local L = g.level
  g.darkX, g.darkSpeed = L.spawnX - 560, 0
  g.time, g.kills = 0, 0
  g.cam = {x = 0, y = -8, shake = 0}
  g.netTimer = 0
  g.usedShrines = {}
  g.dropId = 10000
  g.partyMul = 1 + 0.55 * (#o.ids - 1)
  g.hpMul = g.partyMul * (1 + 0.15 * (g.stage - 1))
  g.stageTime = 0
  g.skillPressed = false
  local rng = love.math.newRandomGenerator(o.seed + 7)
  g.clouds = {}
  for i = 1, 14 do
    g.clouds[i] = {x = rng:random() * 2400, y = 40 + rng:random() * 260, s = 0.6 + rng:random() * 0.9, p = 0.02 + rng:random() * 0.05}
  end
  E.resetIds()
  local st = D.stages[g.stage]
  g.banner = {text = st.name .. " · " .. st.title, sub = st.sub, t = 4}
  g.fadeIn = 1
  if g.stage > 1 then g:grantStartingKit(g.stage) end
  return g
end

-- Starting at a later Canto: you arrive with a random blade and one virtue per Canto skipped.
function Game:grantStartingKit(stage)
  local p = self.me
  p:equip({kind = "weapon", item = D.weaponPool[love.math.random(1, #D.weaponPool)]})
  for _ = 1, stage - 1 do
    local opts = self:rollPerks(1)
    if opts[1] then p:applyPerk(opts[1].id, self) end
  end
end

-- Advance the whole party to Canto n. Weapons, skills, virtues and HP carry over.
function Game:loadStage(n)
  self.stage = n
  self.level = Level.generate(self.seed + n * 7919, n)
  local L = self.level
  self.bullets, self.eshots, self.enemies, self.enemyById = {}, {}, {}, {}
  self.boss, self.bossActive = nil, false
  self.darkX, self.darkSpeed = L.spawnX - 560, 0
  self.stageTime = 0
  self.usedShrines = {}
  self.dropId = 10000
  self.hpMul = self.partyMul * (1 + 0.15 * (n - 1))
  self.perkChoice = nil
  E.resetIds()
  for i, p in ipairs(self.playerList) do
    local x, y = L.spawnX + (i - 1) * 34, L.spawnY - 28
    p.x, p.y, p.vx, p.vy, p.tx, p.ty, p.safeX, p.safeY, p.ride = x, y, 0, 0, x, y, x, y, nil
    if not p.alive then p.alive, p.hp = true, math.floor(p.maxHp * 0.5) end
  end
  self.cam.x = 0
  local st = D.stages[n]
  self.banner = {text = st.name .. " · " .. st.title, sub = st.sub, t = 4}
  self.fadeIn = 1
end

function Game:nextStage()
  if self.result or not self.isHost then return end
  local n = self.stage + 1
  if self.net then self.net:broadcast({t = "stage", n = n}, true) end
  self:loadStage(n)
end

function Game:addPlayer(id, slot)
  local L = self.level
  local p = Player.new(id, L.spawnX + (slot - 1) * 34, L.spawnY - 28, id == self.localId)
  self.players[id] = p
  self.playerList[#self.playerList + 1] = p
end

function Game:removePlayer(id)
  local p = self.players[id]
  if not p or p.isLocal then return end
  self.players[id] = nil
  for i, q in ipairs(self.playerList) do if q == p then table.remove(self.playerList, i); break end end
  self:addText(p:cx(), p.y - 20, "P" .. id .. " disconnected", {1, 1, 1})
end

------------------------------------------------------------------------------ queries
function Game:playerById(id) return self.players[id] end

function Game:nearestPlayer(x, y, maxd)
  local best, bd = nil, maxd
  for _, p in ipairs(self.playerList) do
    if p.alive then
      local d = U.dist(x, y, p:cx(), p:cy())
      if d < bd then best, bd = p, d end
    end
  end
  return best, bd
end

function Game:randomAlivePlayer()
  local alive = {}
  for _, p in ipairs(self.playerList) do if p.alive then alive[#alive + 1] = p end end
  if #alive == 0 then return nil end
  return alive[love.math.random(1, #alive)]
end

------------------------------------------------------------------------------ update
function Game:update(dt, inp)
  if self.paused then return end
  if not self.multiplayer and self.perkChoice then return end -- singleplayer pauses on boon choice
  self.time = self.time + dt
  self.stageTime = self.stageTime + dt
  self.level.clock = self.stageTime
  if self.fadeIn then
    self.fadeIn = self.fadeIn - dt * 1.4
    if self.fadeIn <= 0 then self.fadeIn = nil end
  end
  inp.skillPressed, inp.parryPressed = self.skillPressed, self.parryPressed
  self.skillPressed, self.parryPressed = false, false
  if self.perkChoice or self.result then inp.fire, inp.skillPressed, inp.parryPressed = false, false, false end

  self.me:updateLocal(dt, self, inp)
  for _, p in ipairs(self.playerList) do if not p.isLocal then p:updateRemote(dt) end end
  self:checkShrines()
  self:updateBullets(dt)
  if self.isHost then
    if not self.result then self:hostUpdate(dt) end
  else
    self:clientUpdate(dt)
  end
  self:updateFx(dt)
  self:updateCamera(dt)
  self:netSend(dt)
  if self.banner then
    self.banner.t = self.banner.t - dt
    if self.banner.t <= 0 then self.banner = nil end
  end
end

function Game:hostUpdate(dt)
  local L = self.level
  -- the darkness advances; it speeds up over time and rushes stragglers
  if not self.bossActive then
    local rear = math.huge
    for _, p in ipairs(self.playerList) do if p.alive then rear = math.min(rear, p.x) end end
    local speed = math.min(L.st.dark + self.stageTime * 1.1, 160)
    if rear < math.huge and rear - self.darkX > 640 then speed = speed + (rear - self.darkX - 640) * 0.9 end
    self.darkSpeed = speed
    self.darkX = math.min(self.darkX + speed * dt, L.endX - 40)
  else
    self.darkSpeed = 0
  end
  for _, p in ipairs(self.playerList) do
    p.hitCd = math.max(0, (p.hitCd or 0) - dt)
    if p.alive and p:cx() < self.darkX then self:hurtRaw(p, 34 * (1 - p.stats.darkRes) * dt) end
  end

  -- activate spawns ahead of the lead player
  local front = -math.huge
  for _, p in ipairs(self.playerList) do if p.alive then front = math.max(front, p.x) end end
  for _, s in ipairs(L.spawns) do
    if not s.done and s.x - front < 900 then
      s.done = true
      if s.x > self.darkX + 100 then self:spawnEnemy(s.kind, s.x, s.y, s.elite) end
    end
  end

  for _, e in ipairs(self.enemies) do E.update(e, dt, self) end
  local darkX, fallY = self.darkX, L.H * L.TILE + 120
  U.removeIf(self.enemies, function(e)
    local gone = e.dead or e.x + e.w < darkX - 30 or e.y > fallY
    if gone then self.enemyById[e.id] = nil end
    return gone
  end)

  self:updateEnemyShots(dt)

  for _, pk in ipairs(L.pickups) do
    if not pk.taken then
      for _, p in ipairs(self.playerList) do
        if p.alive and U.circleRect(pk.x, pk.y, 16, p.x, p.y, p.w, p.h) and not (pk.kind == "heal" and p.hp >= p.maxHp)
           and not (pk.lockId == p.id and self.time < (pk.lockT or 0)) then
          self:takePickup(pk, p)
          break
        end
      end
    end
  end

  if L.st.final and not self.boss then
    for _, p in ipairs(self.playerList) do
      if p.alive and p.x > L.arenaX + 4 * L.TILE then self:startBoss(); break end
    end
  end
  if L.exitX then
    for _, p in ipairs(self.playerList) do
      if p.alive and p:cx() > L.exitX then self:nextStage(); return end
    end
  end
  if self.boss then self.boss:update(dt, self) end

  -- a living player at a shrine revives fallen allies there
  if not self.bossActive then
    for _, s in ipairs(L.shrines) do
      for _, p in ipairs(self.playerList) do
        if p.alive and math.abs(p:cx() - s.x) < 60 and math.abs(p.y + p.h - s.y) < 60 then
          for _, q in ipairs(self.playerList) do
            if not q.alive then
              q.alive, q.hp = true, math.floor(q.maxHp * 0.5)
              self:teleportPlayer(q, s.x - q.w / 2, s.y - q.h - 2)
              self:fxEvent({k = "revive", i = q.id})
            end
          end
        end
      end
    end
  end

  local anyAlive = false
  for _, p in ipairs(self.playerList) do if p.alive then anyAlive = true end end
  if not anyAlive then self:endGame("lose") end
end

function Game:clientUpdate(dt)
  self.darkX = self.darkX + (self.darkSpeed or 0) * dt
  for _, e in ipairs(self.enemies) do
    -- extrapolate between 20Hz snapshots (vertical only for flyers; walkers stay on the ground)
    e.x = e.x + (e.vx or 0) * dt
    if e.kind == "shade" then e.y = e.y + (e.vy or 0) * dt end
    e.flash = math.max(0, (e.flash or 0) - dt)
  end
  self:updateEnemyShots(dt)
  if self.boss then
    self.boss.anim = self.boss.anim + dt
    self.boss.flash = math.max(0, self.boss.flash - dt)
  end
end

------------------------------------------------------------------------------ host-side combat
function Game:spawnEnemy(kind, x, y, elite)
  local e = E.new(kind, x, y, self.hpMul, elite)
  self.enemies[#self.enemies + 1] = e
  self.enemyById[e.id] = e
  return e
end

function Game:spawnEnemyShot(x, y, a, speed, dmg, r, ownerId)
  self.eshots[#self.eshots + 1] = {x = x, y = y, vx = math.cos(a) * speed, vy = math.sin(a) * speed, r = r, dmg = dmg,
                                   life = 4, isShot = true, ownerId = ownerId}
end

function Game:updateEnemyShots(dt)
  local L = self.level
  for _, s in ipairs(self.eshots) do
    if s.g then s.vy = s.vy + s.g * dt end
    s.x, s.y, s.life = s.x + s.vx * dt, s.y + s.vy * dt, s.life - dt
    if s.life <= 0 or L:solidAtPixel(s.x, s.y) then
      s.dead = true
      if s.explode and self.isHost then
        self:hurtPlayersInCircle(s.x, s.y, s.explode, s.dmg, nil)
        self:fxEvent({k = "boom", x = s.x, y = s.y, r = s.explode, c = 1})
      end
    end
    if self.isHost and not s.dead then
      for _, p in ipairs(self.playerList) do
        if p.alive and p.invuln <= 0 and U.circleRect(s.x, s.y, s.r, p.x, p.y, p.w, p.h) then
          self:hurtPlayer(p, s.dmg, s)
          s.dead = true
          break
        end
      end
    end
  end
  U.removeIf(self.eshots, function(s) return s.dead end)
end

function Game:hurtPlayer(p, dmg, src)
  if not p.alive or p.invuln > 0 or (p.hitCd or 0) > 0 then return false end
  if p.parryT > 0 then self:parried(p, src); return false end
  if src and src.elite then dmg = dmg * 1.3 end
  p.hitCd = 0.5
  self:hurtRaw(p, dmg)
  self:fxEvent({k = "hurt", i = p.id, d = dmg})
  return true
end

function Game:hurtRaw(p, amt)
  if not p.alive then return end
  p.hp = p.hp - amt
  if p.hp <= 0 then
    p.hp, p.alive = 0, false
    self:fxEvent({k = "died", i = p.id, x = p:cx(), y = p:cy()})
  end
end

function Game:hurtPlayersInRect(x, y, w, h, dmg, src)
  for _, p in ipairs(self.playerList) do
    if p.alive and U.aabb(x, y, w, h, p.x, p.y, p.w, p.h) then self:hurtPlayer(p, dmg, src) end
  end
end

function Game:hurtPlayersNearSegment(x1, y1, x2, y2, thick, dmg, src)
  for _, p in ipairs(self.playerList) do
    if p.alive and U.rectSeg(p.x, p.y, p.w, p.h, x1, y1, x2, y2, thick) then self:hurtPlayer(p, dmg, src) end
  end
end

function Game:hurtPlayersInCircle(x, y, r, dmg, src)
  for _, p in ipairs(self.playerList) do
    if p.alive and U.circleRect(x, y, r, p.x, p.y, p.w, p.h) then self:hurtPlayer(p, dmg, src) end
  end
end

-- A hit landed during a parry window: negate it and punish the attacker.
function Game:parried(p, src)
  p.hitCd = 0.6 -- covers the rest of a multi-frame attack (beams, lunges)
  if src and src.isShot then
    src.dead = true
    self:fireHostBolt(p, "reflect", src.x, src.y, U.atan2(-src.vy, -src.vx))
  elseif src and src.isBoss then
    if src.state == "slamDrop" then src:stagger(self) end
  elseif src and src.kind then
    src.stun, src.tele, src.state = D.parry.stun, nil, "idle"
    src.kbx = (src.x + src.w / 2 > p:cx() and 1 or -1) * 200
  end
  self:fxEvent({k = "parry", i = p.id, x = p:cx(), y = p:cy()})
end

function Game:damageEnemy(e, dmg, owner)
  if e.dead then return end
  e.hp, e.flash = e.hp - dmg, 0.08
  if e.hp <= 0 then
    e.dead = true
    self.kills = self.kills + 1
    local cx, cy = e.x + e.w / 2, e.y + e.h / 2
    self:fxEvent({k = "kill", x = cx, y = cy, by = owner})
    if love.math.random() < 0.13 then
      local gy = self.level:groundBelow(cx, e.y)
      if gy then
        self.dropId = self.dropId + 1
        local pk = {id = self.dropId, kind = "heal", item = "heal", x = cx, y = gy - 16, taken = false}
        self:addPickup(pk)
        if self.net then self.net:broadcast({t = "drop", p = pk}, true) end
      end
    end
  end
end

function Game:damageBoss(dmg)
  local b = self.boss
  if not b or not b:vulnerable() then return end
  b.hp, b.flash = b.hp - dmg, 0.08
  if b.hp <= 0 then
    b.hp, b.state, b.t, b.teles = 0, "dying", 2.5, {}
    for _, e in ipairs(self.enemies) do e.dead = true end
    self.eshots = {}
    self:fxEvent({k = "banner", text = "The Devourer falls!"})
    self:fxEvent({k = "shake", a = 20})
  end
end

function Game:addPickup(pk)
  self.level.pickups[#self.level.pickups + 1] = pk
  self.level.pickupById[pk.id] = pk
end

function Game:takePickup(pk, p)
  pk.taken = true
  local old = p:weaponId()
  if pk.kind == "heal" then p.hp = math.min(p.maxHp, p.hp + 20)
  elseif p.isLocal then p:equip(pk)
  elseif pk.kind == "weapon" then p.remoteWeapon = pk.item end
  self:pickupFx(pk, p)
  if self.net then self.net:broadcast({t = "take", id = pk.id, who = p.id}, true) end
  -- swapping blades leaves your old one on the ground for someone else
  if pk.kind == "weapon" and old ~= pk.item then
    self.dropId = self.dropId + 1
    local drop = {id = self.dropId, kind = "weapon", item = old, x = pk.x, y = pk.y, taken = false, lockId = p.id, lockT = self.time + 1.5}
    self:addPickup(drop)
    if self.net then self.net:broadcast({t = "drop", p = drop}, true) end
  end
end

function Game:pickupFx(pk, p)
  local label
  if pk.kind == "weapon" then label = D.weapons[pk.item].name
  elseif pk.kind == "skill" then label = D.skills[pk.item].name
  else label = "+20 HP" end
  self:addText(pk.x, pk.y - 20, label, p.color)
  self:addRing(pk.x, pk.y, 30, p.color, 0.35)
end

function Game:startBoss()
  local L = self.level
  self.bossActive = true
  L:setGate(true)
  self.boss = Boss.new(self)
  for _, p in ipairs(self.playerList) do
    if p.alive and p.x < L.arenaX + 8 then self:teleportPlayer(p, L.arenaX + 60 + p.id * 26, L.arenaY - p.h - 2) end
  end
  self:fxEvent({k = "shake", a = 10})
  self:fxEvent({k = "banner", text = "THE DEVOURER AWAKENS"})
end

function Game:teleportPlayer(p, x, y)
  if p.isLocal then
    p.x, p.y, p.vx, p.vy, p.safeX, p.safeY = x, y, 0, 0, x, y
  else
    p.x, p.y, p.tx, p.ty = x, y, x, y
    if self.net then self.net:broadcast({t = "tp", i = p.id, x = x, y = y}, true) end
  end
end

function Game:endGame(result)
  if self.result then return end
  self.result = result
  self.endTime = self.time
  if self.isHost and self.net then self.net:broadcast({t = "end", r = result, k = self.kills, tm = self.time}, true) end
end

------------------------------------------------------------------------------ events
-- Something the local player caused that the host must resolve (damage, healing, darkness push).
function Game:localEvent(name, data)
  if self.isHost then self:handleEvent(self.me, name, data)
  elseif self.net then self.net:toServer({t = "ev", n = name, d = data}, true) end
end

function Game:handleEvent(p, name, data)
  if name == "spike" then
    if p.alive then
      self:hurtRaw(p, 14)
      self:fxEvent({k = "hurt", i = p.id, d = 14})
    end
  elseif name == "fall" then
    if p.alive then
      self:hurtRaw(p, 15)
      self:fxEvent({k = "hurt", i = p.id, d = 15})
    end
  elseif name == "heal" then
    if type(data.mh) == "number" then p.maxHp = U.clamp(math.floor(data.mh), 1, 600) end
    if p.alive and type(data.amt) == "number" then p.hp = math.min(p.maxHp, p.hp + math.max(0, data.amt)) end
  elseif name == "parry" then
    if not p.isLocal then p.parryT = U.clamp(tonumber(data.w) or D.parry.window, 0, 0.35) end
  elseif name == "flare" then
    local x, y = tonumber(data.x) or p:cx(), tonumber(data.y) or p:cy()
    self.darkX = self.darkX - 260
    for _, e in ipairs(self.enemies) do
      if U.dist(x, y, e.x + e.w / 2, e.y + e.h / 2) < 340 then e.stun, e.tele, e.state = 2.2, nil, "idle" end
    end
    self:fxEvent({k = "flare", x = x, y = y})
  end
end

-- Visual/state event: applied locally and (on the host) mirrored to every client.
function Game:fxEvent(e)
  self:applyFx(e)
  if self.isHost and self.net then self.net:broadcast({t = "fx", e = e}, true) end
end

function Game:applyFx(e)
  local k = e.k
  if k == "shake" then
    self.cam.shake = math.max(self.cam.shake, tonumber(e.a) or 4)
  elseif k == "strike" then
    self:addRectFx(e.x, e.y, e.w, e.h, {0.75, 0.6, 1}, 0.3)
    self:addParticles(e.x + e.w / 2, e.y + e.h, 14, {0.7, 0.6, 1}, 200, 0.4)
  elseif k == "boom" then
    self:addRing(e.x, e.y, e.r or 80, {1, 0.6, 0.25}, 0.4)
    self:addParticles(e.x, e.y, 18, {0.35, 0.3, 0.28}, 260, 0.6)
    if e.c then self:addParticles(e.x, e.y, 12, {1, 0.55, 0.15}, 220, 0.4) end
  elseif k == "kill" then
    self:addParticles(e.x, e.y, 18, {0.12, 0.09, 0.08}, 240, 0.6)
    self:addParticles(e.x, e.y, 8, {1, 0.55, 0.2}, 200, 0.4)
    self:addRing(e.x, e.y, 26, D.gold, 0.25)
    if e.by == self.localId and self.me.stats.leech > 0 and self.me.alive then
      self:localEvent("heal", {amt = self.me.stats.leech})
    end
  elseif k == "hurt" then
    local p = self.players[e.i]
    if p then
      p.hurt = 0.35
      self:addText(p:cx(), p.y - 8, "-" .. math.floor(e.d or 0), {1, 0.35, 0.35})
      if p.isLocal then self.cam.shake = math.max(self.cam.shake, 6) end
    end
  elseif k == "died" then
    local p = self.players[e.i]
    if p then
      p.alive = false
      self:addParticles(e.x or p:cx(), e.y or p:cy(), 30, p.color, 300, 0.8)
      if p.isLocal then
        self.banner = {text = self.multiplayer and "Consumed... an ally can revive you at a shrine" or "Consumed by the dark", t = 4}
      end
    end
  elseif k == "revive" then
    local p = self.players[e.i]
    if p then
      p.alive = true
      self:addRing(p:cx(), p:cy(), 50, p.color, 0.5)
    end
  elseif k == "parry" then
    local p = self.players[e.i]
    self:addRing(e.x, e.y, 34, D.gold, 0.3)
    self:addParticles(e.x, e.y, 14, {1, 0.88, 0.5}, 260, 0.3)
    self:addText(e.x, e.y - 34, "Parry!", D.gold)
    if p and p.isLocal then
      p.parryCd, p.riposteT = 0, D.parry.riposteTime
      self.cam.shake = math.max(self.cam.shake, 5)
      if p.stats.parryHeal > 0 then self:localEvent("heal", {amt = p.stats.parryHeal}) end
    end
  elseif k == "flare" then
    self:addRing(e.x, e.y, 340, {1, 0.9, 0.5}, 0.5)
    self:addRing(e.x, e.y, 160, {1, 1, 0.8}, 0.3)
    self.flashT = 0.25
  elseif k == "banner" then
    self.banner = {text = tostring(e.text), t = 3}
  end
end

------------------------------------------------------------------------------ melee
local function inArc(x, y, a, reach, arc, tx, ty, tr)
  local dx, dy = tx - x, ty - y
  local d = math.sqrt(dx * dx + dy * dy)
  if d > reach + tr then return false end
  if d < tr + 10 then return true end
  local diff = math.abs((U.atan2(dy, dx) - a + math.pi) % (2 * math.pi) - math.pi)
  return diff <= arc / 2 + math.atan(tr / d)
end

-- Local player swings: show it, resolve it (host = real damage, client = prediction), tell others.
function Game:playerSwing(p, wid, x, y, a, idx, mul, reachMul)
  p:startSwingFx(wid, a, idx)
  local hit = self:resolveSwing(p, wid, x, y, a, idx, mul, reachMul)
  if self.net then
    local msg = {t = "swing", o = p.id, w = wid, x = x, y = y, a = a, i = idx, dm = mul, rm = reachMul}
    if self.isHost then self.net:broadcast(msg, true) else self.net:toServer(msg, true) end
  end
  return hit
end

function Game:resolveSwing(p, wid, x, y, a, idx, mul, reachMul)
  local w = D.weapons[wid]
  local finisher = idx == w.combo
  local reach = w.reach * (reachMul or 1)
  local arc = w.arc * (finisher and 1.25 or 1)
  local knock = w.knock * (finisher and 1.5 or 1)
  local hitAny = false
  for _, e in ipairs(self.enemies) do
    local ecx, ecy = e.x + e.w / 2, e.y + e.h / 2
    if not e.dead and inArc(x, y, a, reach, arc, ecx, ecy, math.max(e.w, e.h) / 2) then
      local m = mul
      local riposte = (e.stun or 0) > 0
      if riposte then m = m * (w.riposte or 2) end
      local dmg = w.dmg * m
      local dir = ecx >= x and 1 or -1
      if self.isHost then
        self:damageEnemy(e, dmg, p.id)
        E.knock(e, dir, knock)
        if finisher and not D.enemies[e.kind].heavy then e.stun = math.max(e.stun, 0.35) end
      else
        e.flash = 0.08
      end
      self:addText(ecx, e.y - 6, (riposte and "Riposte! " or "") .. math.floor(dmg + 0.5), riposte and D.gold or {1, 0.95, 0.85}, not riposte)
      self:addParticles(ecx - dir * e.w * 0.3, ecy, 6, {1, 0.9, 0.6}, 160, 0.25)
      hitAny = true
    end
  end
  local b = self.boss
  if b and b.state ~= "intro" and b.state ~= "dying" and inArc(x, y, a, reach, arc, b.x, b.y, b.r) then
    local dmg = w.dmg * mul * (b.state == "stagger" and 1.5 or 1)
    if self.isHost then self:damageBoss(dmg) else b.flash = 0.08 end
    self:addText(b.x + (x - b.x) * 0.5, b.y + (y - b.y) * 0.5, tostring(math.floor(dmg + 0.5)), {1, 0.95, 0.85}, true)
    self:addParticles(b.x + (x - b.x) * 0.6, b.y + (y - b.y) * 0.6, 6, {1, 0.85, 0.4}, 160, 0.25)
    hitAny = true
  end
  -- blades cut enemy missiles out of the air
  for _, s in ipairs(self.eshots) do
    if not s.dead and inArc(x, y, a, reach + 8, arc, s.x, s.y, s.r) then
      s.dead = true
      self:addParticles(s.x, s.y, 8, {1, 0.85, 0.5}, 180, 0.3)
    end
  end
  if w.quake and finisher then
    local qy = y + 14
    self:addRing(x, qy, w.quake, {0.75, 0.6, 0.4}, 0.35)
    self:addParticles(x, qy, 14, {0.6, 0.5, 0.38}, 220, 0.45)
    if self.isHost then
      for _, e in ipairs(self.enemies) do
        if not e.dead and U.circleRect(x, qy, w.quake, e.x, e.y, e.w, e.h) and not inArc(x, y, a, reach, arc, e.x + e.w / 2, e.y + e.h / 2, math.max(e.w, e.h) / 2) then
          self:damageEnemy(e, w.dmg * mul * 0.6, p.id)
          E.knock(e, (e.x + e.w / 2 >= x) and 1 or -1, 200)
        end
      end
    end
    if p.isLocal then self.cam.shake = math.max(self.cam.shake, 6) end
  end
  if hitAny and p.isLocal then self.cam.shake = math.max(self.cam.shake, finisher and 4 or 2) end
  return hitAny
end

------------------------------------------------------------------------------ player bolts
function Game:firePlayerShot(p, wid, x, y, angles)
  local msg = {t = "shot", o = p.id, w = wid, x = x, y = y, a = angles, dm = p.stats.dmg, pc = 0}
  self:spawnBullets(msg)
  self:addParticles(x, y, 3, D.bolts[wid].color, 90, 0.12)
  if self.net then
    if self.isHost then self.net:broadcast(msg, true) else self.net:toServer(msg, true) end
  end
end

-- host-created bolt owned by a player (a parried missile flying back)
function Game:fireHostBolt(p, wid, x, y, a)
  local msg = {t = "shot", o = p.id, w = wid, x = x, y = y, a = {a}, dm = 1, pc = 0, r = true}
  self:spawnBullets(msg)
  if self.net then self.net:broadcast(msg, true) end
end

function Game:validShot(m)
  if type(m.a) ~= "table" or #m.a > 4 or not D.bolts[m.w] then return false end
  if type(m.x) ~= "number" or type(m.y) ~= "number" then return false end
  for _, a in ipairs(m.a) do if type(a) ~= "number" then return false end end
  m.dm = U.clamp(tonumber(m.dm) or 1, 0.5, 6)
  m.pc = U.clamp(tonumber(m.pc) or 0, 0, 10)
  return true
end

function Game:spawnBullets(m)
  local w = D.bolts[m.w]
  for _, a in ipairs(m.a) do
    self.bullets[#self.bullets + 1] = {
      x = m.x, y = m.y, vx = math.cos(a) * w.speed, vy = math.sin(a) * w.speed,
      owner = m.o, w = m.w, dmg = w.dmg * (m.dm or 1), pierce = (w.pierce or 0) + (m.pc or 0),
      life = w.life, bounces = w.bounces or 0, hit = {}, size = w.size, grav = w.gravity, explode = w.explode,
    }
  end
end

function Game:updateBullets(dt)
  local L = self.level
  for _, b in ipairs(self.bullets) do
    b.life = b.life - dt
    if b.grav then b.vy = b.vy + b.grav * dt end
    local steps = math.max(1, math.ceil(math.sqrt(b.vx * b.vx + b.vy * b.vy) * dt / 10))
    local sdt = dt / steps
    for _ = 1, steps do
      local nx, ny = b.x + b.vx * sdt, b.y + b.vy * sdt
      if L:solidAtPixel(nx, ny) then
        if b.bounces > 0 then
          b.bounces = b.bounces - 1
          local hx, hy = L:solidAtPixel(nx, b.y), L:solidAtPixel(b.x, ny)
          if hx then b.vx = -b.vx end
          if hy then b.vy = -b.vy end
          if not hx and not hy then b.vx, b.vy = -b.vx, -b.vy end
          b.hit = {}
        elseif b.explode then
          self:explode(b); break
        else
          b.dead = true
          self:addParticles(b.x, b.y, 3, D.bolts[b.w].color, 80, 0.15)
          break
        end
      else
        b.x, b.y = nx, ny
      end
      if self:bulletHits(b) then break end
    end
    if b.life <= 0 and not b.dead then
      if b.explode then self:explode(b) end
      b.dead = true
    end
  end
  U.removeIf(self.bullets, function(b) return b.dead end)
end

function Game:bulletHits(b)
  for _, e in ipairs(self.enemies) do
    if not e.dead and not b.hit[e.id] and U.circleRect(b.x, b.y, b.size, e.x, e.y, e.w, e.h) then
      if b.explode then self:explode(b); return true end
      b.hit[e.id] = true
      if self.isHost then self:damageEnemy(e, b.dmg, b.owner) else e.flash = 0.08 end
      self:addText(b.x, b.y - 6, tostring(math.floor(b.dmg + 0.5)), {1, 0.9, 0.6}, true)
      self:addParticles(b.x, b.y, 4, D.bolts[b.w].color, 120, 0.2)
      if b.pierce > 0 then b.pierce = b.pierce - 1 else b.dead = true; return true end
    end
  end
  local boss = self.boss
  if boss and boss.state ~= "intro" and boss.state ~= "dying" and not b.hit.boss
     and U.dist(b.x, b.y, boss.x, boss.y) < boss.r + b.size then
    if b.explode then self:explode(b); return true end
    b.hit.boss = true
    if self.isHost then self:damageBoss(b.dmg) else boss.flash = 0.08 end
    self:addText(b.x, b.y - 6, tostring(math.floor(b.dmg + 0.5)), {1, 0.9, 0.6}, true)
    self:addParticles(b.x, b.y, 4, D.bolts[b.w].color, 120, 0.2)
    if b.pierce > 0 then b.pierce = b.pierce - 1 else b.dead = true; return true end
  end
  return false
end

function Game:explode(b)
  b.dead = true
  local r = b.explode
  self:addRing(b.x, b.y, r, {1, 0.55, 0.25}, 0.35)
  self:addParticles(b.x, b.y, 16, {1, 0.5, 0.2}, 260, 0.45)
  self.cam.shake = math.max(self.cam.shake, 4)
  if not self.isHost then return end
  for _, e in ipairs(self.enemies) do
    if U.circleRect(b.x, b.y, r, e.x, e.y, e.w, e.h) then self:damageEnemy(e, b.dmg, b.owner) end
  end
  if self.boss and U.dist(b.x, b.y, self.boss.x, self.boss.y) < r + self.boss.r then self:damageBoss(b.dmg) end
end

------------------------------------------------------------------------------ shrines / boons
function Game:checkShrines()
  local p = self.me
  if not p.alive or self.perkChoice then return end
  for _, s in ipairs(self.level.shrines) do
    if not self.usedShrines[s.id] and math.abs(p:cx() - s.x) < 34 and math.abs(p.y + p.h - s.y) < 40 then
      self.usedShrines[s.id] = true
      self.perkChoice = {options = self:rollPerks(3)}
      self:addRing(s.x, s.y - 30, 60, {1, 0.85, 0.5}, 0.5)
      self:localEvent("heal", {amt = math.floor(p.maxHp * 0.3)})
      return
    end
  end
end

function Game:rollPerks(n)
  local pool = {}
  for _, pk in ipairs(D.perks) do
    if not (pk.id == "jump" and self.me.stats.jumps >= 2) and not (pk.id == "lantern" and self.me.stats.darkRes >= 0.8) then
      pool[#pool + 1] = pk
    end
  end
  local out = {}
  for _ = 1, n do
    if #pool == 0 then break end
    out[#out + 1] = table.remove(pool, love.math.random(1, #pool))
  end
  return out
end

function Game:choosePerk(i)
  local pc = self.perkChoice
  if not pc or not pc.options[i] then return end
  local perk = pc.options[i]
  self.perkChoice = nil
  self.me:applyPerk(perk.id, self)
  self:addText(self.me:cx(), self.me.y - 24, perk.name, {1, 0.85, 0.5})
end

function Game:perkCardRect(i, n)
  local w, h, gap = 300, 190, 30
  local total = n * w + (n - 1) * gap
  return SW / 2 - total / 2 + (i - 1) * (w + gap), 250, w, h
end

------------------------------------------------------------------------------ input
function Game:keypressed(key)
  local p = self.me
  if self.perkChoice then
    local n = tonumber(key)
    if n then self:choosePerk(n); return end
  end
  if key == "w" or key == "space" then p.jumpBuffer = 0.12
  elseif key == "lshift" or key == "rshift" or key == "e" then self.skillPressed = true
  elseif key == "f" then self.parryPressed = true end
end

function Game:mousepressed(x, y, button)
  if self.perkChoice then
    if button == 1 then
      local n = #self.perkChoice.options
      for i = 1, n do
        local rx, ry, rw, rh = self:perkCardRect(i, n)
        if x >= rx and x <= rx + rw and y >= ry and y <= ry + rh then self:choosePerk(i); return end
      end
    end
    return
  end
  if button == 2 then self.parryPressed = true end
end

function Game:wheelmoved() end

------------------------------------------------------------------------------ network
function Game:netSend(dt)
  if not self.net then return end
  self.netTimer = self.netTimer + dt
  if self.isHost then
    if self.netTimer >= 1 / 20 then
      self.netTimer = 0
      self.net:broadcast(self:snapshot(), false)
    end
  elseif self.netTimer >= 1 / 30 then
    self.netTimer = 0
    local p = self.me
    self.net:toServer({t = "p", x = p.x, y = p.y, a = p.aim, w = p:weaponId(), iv = p.invuln > 0,
                       sh = p.shieldTime > 0, mh = p.maxHp, dr = p.stats.darkRes}, false)
  end
end

function Game:snapshot()
  local ps, es, ss = {}, {}, {}
  for _, p in ipairs(self.playerList) do
    ps[#ps + 1] = {i = p.id, x = p.isLocal and p.x or p.tx, y = p.isLocal and p.y or p.ty, a = p.aim,
                   h = p.hp, mh = p.maxHp, al = p.alive, w = p:weaponId(), sh = p:hasShield() and true or false}
  end
  for _, e in ipairs(self.enemies) do
    es[#es + 1] = {i = e.id, k = e.kind, x = e.x, y = e.y, vx = e.vx, vy = e.vy, h = e.hp, m = e.maxHp,
                   f = e.face, s = e.state, st = e.stun > 0, tl = e.tele, el = e.elite}
  end
  for _, s in ipairs(self.eshots) do ss[#ss + 1] = {s.x, s.y, s.vx, s.vy, s.r, s.g or 0} end
  local snap = {t = "s", sg = self.stage, d = self.darkX, ds = self.darkSpeed, tm = self.time, sc = self.stageTime, p = ps, e = es, es = ss, ba = self.bossActive}
  if self.boss then snap.b = self.boss:snap() end
  return snap
end

function Game:applySnapshot(s)
  local L = self.level
  if s.sg ~= self.stage then return end -- stale packet from the previous Canto
  self.darkX = tonumber(s.d) or self.darkX
  self.darkSpeed = tonumber(s.ds) or 0
  self.time = tonumber(s.tm) or self.time
  local sc = tonumber(s.sc)
  if sc then
    -- ease the stage clock (drives moving platforms) toward the host's
    if math.abs(sc - self.stageTime) > 0.5 then self.stageTime = sc
    else self.stageTime = self.stageTime + (sc - self.stageTime) * 0.2 end
  end
  for _, r in ipairs(s.p or {}) do
    local p = self.players[r.i]
    if p then
      p.hp, p.maxHp = r.h or p.hp, r.mh or p.maxHp
      if p.isLocal then
        if r.al ~= nil then p.alive = r.al end
      else
        p.tx, p.ty, p.aim, p.alive = r.x, r.y, r.a or 0, r.al
        p.remoteWeapon, p.remoteShield = D.weapons[r.w] and r.w or "spada", r.sh
      end
    end
  end
  local seen, list = {}, {}
  for _, r in ipairs(s.e or {}) do
    local e = self.enemyById[r.i]
    if not e and D.enemies[r.k] then
      local d = D.enemies[r.k]
      e = {id = r.i, kind = r.k, w = d.w, h = d.h, flash = 0, stun = 0}
      self.enemyById[r.i] = e
    end
    if e then
      if e.hp and r.h < e.hp then e.flash = 0.08 end
      e.x, e.y, e.vx, e.vy, e.hp, e.maxHp = r.x, r.y, r.vx, r.vy, r.h, r.m
      e.face, e.state, e.tele, e.stun, e.elite = r.f or 1, r.s, r.tl, r.st and 1 or 0, r.el
      list[#list + 1] = e
      seen[r.i] = true
    end
  end
  for id in pairs(self.enemyById) do if not seen[id] then self.enemyById[id] = nil end end
  self.enemies = list
  self.eshots = {}
  for _, r in ipairs(s.es or {}) do
    self.eshots[#self.eshots + 1] = {x = r[1], y = r[2], vx = r[3], vy = r[4], r = r[5], g = (r[6] or 0) ~= 0 and r[6] or nil, life = 1}
  end
  if s.b then
    if self.boss then self.boss:applySnap(s.b) else self.boss = Boss.fromSnap(s.b) end
  end
  if s.ba and not L.gateClosed then
    L:setGate(true)
    self.bossActive = true
  end
end

function Game:onMessage(msg, fromId)
  local t = msg.t
  if self.isHost then
    local p = self.players[fromId]
    if not p then return end
    if t == "p" then
      if type(msg.x) == "number" and type(msg.y) == "number" then p.tx, p.ty = msg.x, msg.y end
      p.aim = tonumber(msg.a) or p.aim
      p.remoteWeapon = D.weapons[msg.w] and msg.w or "spada"
      p.invuln = msg.iv and 0.15 or 0
      p.remoteShield = msg.sh and true or false
      if type(msg.mh) == "number" then p.maxHp = U.clamp(math.floor(msg.mh), 1, 600) end
      if type(msg.dr) == "number" then p.stats.darkRes = U.clamp(msg.dr, 0, 0.8) end
    elseif t == "swing" then
      if D.weapons[msg.w] and type(msg.x) == "number" and type(msg.y) == "number" and type(msg.a) == "number" then
        msg.o = fromId
        msg.i = U.clamp(math.floor(tonumber(msg.i) or 1), 1, D.weapons[msg.w].combo)
        msg.dm = U.clamp(tonumber(msg.dm) or 1, 0.5, 12)
        msg.rm = U.clamp(tonumber(msg.rm) or 1, 1, 2)
        -- trust the client's position only near where we last saw them
        msg.x = U.clamp(msg.x, p:cx() - 160, p:cx() + 160)
        msg.y = U.clamp(msg.y, p:cy() - 160, p:cy() + 160)
        p:startSwingFx(msg.w, msg.a, msg.i)
        self:resolveSwing(p, msg.w, msg.x, msg.y, msg.a, msg.i, msg.dm, msg.rm)
        self.net:broadcast(msg, true)
      end
    elseif t == "shot" then
      msg.o = fromId
      msg.r = nil
      if self:validShot(msg) then
        self:spawnBullets(msg)
        self.net:broadcast(msg, true)
      end
    elseif t == "ev" then
      if type(msg.d) == "table" and type(msg.n) == "string" then self:handleEvent(p, msg.n, msg.d) end
    end
  else
    if t == "s" then self:applySnapshot(msg)
    elseif t == "shot" then
      if (msg.r or msg.o ~= self.localId) and self:validShot(msg) then self:spawnBullets(msg) end
    elseif t == "swing" then
      local p = self.players[msg.o]
      if p and not p.isLocal and D.weapons[msg.w] then
        p:startSwingFx(msg.w, msg.a, msg.i or 1)
        self:resolveSwing(p, msg.w, msg.x, msg.y, msg.a, msg.i or 1, msg.dm or 1, msg.rm or 1)
      end
    elseif t == "fx" then
      if type(msg.e) == "table" then self:applyFx(msg.e) end
    elseif t == "take" then
      local pk = self.level.pickupById[msg.id]
      local p = self.players[msg.who]
      if pk and not pk.taken then
        pk.taken = true
        if p then
          if msg.who == self.localId and pk.kind ~= "heal" then p:equip(pk)
          elseif pk.kind == "weapon" then p.remoteWeapon = pk.item end
          self:pickupFx(pk, p)
        end
      end
    elseif t == "drop" then
      local pk = msg.p
      if type(pk) == "table" and type(pk.id) == "number" and not self.level.pickupById[pk.id] then
        pk.taken = false
        self:addPickup(pk)
      end
    elseif t == "stage" then
      local n = tonumber(msg.n)
      if n and D.stages[n] and n ~= self.stage then self:loadStage(n) end
    elseif t == "tp" then
      local p = self.players[msg.i]
      if p and p.isLocal then
        p.x, p.y, p.vx, p.vy, p.safeX, p.safeY = msg.x, msg.y, 0, 0, msg.x, msg.y
      end
    elseif t == "end" then
      self.kills = tonumber(msg.k) or self.kills
      self:endGame(msg.r)
    end
  end
end

------------------------------------------------------------------------------ camera / fx
function Game:updateCamera(dt)
  local L = self.level
  local target = self.me
  if not target.alive then
    for _, p in ipairs(self.playerList) do if p.alive then target = p; break end end
  end
  local tx = target:cx() - SW * 0.42
  local minX, maxX = 0, L.W * L.TILE - SW
  if self.bossActive then
    minX = L.arenaX - 16
    maxX = math.max(minX, L.arenaEndX + 64 - SW)
  end
  self.cam.x = U.lerp(self.cam.x, U.clamp(tx, minX, maxX), math.min(1, dt * 6))
  self.cam.shake = math.max(0, self.cam.shake - dt * 30)
  if self.flashT then
    self.flashT = self.flashT - dt
    if self.flashT <= 0 then self.flashT = nil end
  end
end

function Game:addParticles(x, y, n, c, speed, life)
  for _ = 1, n do
    local a = love.math.random() * math.pi * 2
    local s = speed * (0.3 + love.math.random() * 0.7)
    self.fxList[#self.fxList + 1] = {k = "p", x = x, y = y, vx = math.cos(a) * s, vy = math.sin(a) * s,
                                     life = life, max = life, c = c, size = 2 + love.math.random() * 2}
  end
end
function Game:addText(x, y, text, c, small)
  self.fxList[#self.fxList + 1] = {k = "text", x = x, y = y, text = text, c = c, life = 0.8, max = 0.8, small = small}
end
function Game:addRing(x, y, r, c, life)
  self.fxList[#self.fxList + 1] = {k = "ring", x = x, y = y, r = r, c = c, life = life, max = life}
end
function Game:addRectFx(x, y, w, h, c, life)
  self.fxList[#self.fxList + 1] = {k = "rect", x = x, y = y, w = w, h = h, c = c, life = life, max = life}
end

function Game:updateFx(dt)
  for _, f in ipairs(self.fxList) do
    f.life = f.life - dt
    if f.k == "p" then
      f.x, f.y = f.x + f.vx * dt, f.y + f.vy * dt
      f.vx, f.vy = f.vx * (1 - dt * 3), f.vy * (1 - dt * 3) + 300 * dt
    elseif f.k == "text" then
      f.y = f.y - 40 * dt
    end
  end
  U.removeIf(self.fxList, function(f) return f.life <= 0 end)
  if #self.fxList > 900 then
    local trimmed = {}
    for i = #self.fxList - 700, #self.fxList do trimmed[#trimmed + 1] = self.fxList[i] end
    self.fxList = trimmed
  end
end

------------------------------------------------------------------------------ drawing
local PARCH, INK, GOLD, CRIMSON = D.parchment, D.ink, D.gold, D.crimson

-- Parchment panel with a gilded double border.
local function panel(x, y, w, h, alpha)
  local g = love.graphics
  g.setColor(0.08, 0.05, 0.03, 0.35 * (alpha or 1))
  g.rectangle("fill", x + 3, y + 4, w, h, 6, 6)
  g.setColor(PARCH[1], PARCH[2], PARCH[3], 0.96 * (alpha or 1))
  g.rectangle("fill", x, y, w, h, 6, 6)
  g.setLineWidth(2)
  g.setColor(GOLD[1], GOLD[2], GOLD[3], alpha or 1)
  g.rectangle("line", x + 3, y + 3, w - 6, h - 6, 4, 4)
  g.setLineWidth(1)
  g.setColor(0.45, 0.32, 0.15, alpha or 1)
  g.rectangle("line", x, y, w, h, 6, 6)
end
Game.panel = panel

local function drawTele(t, time)
  local g = love.graphics
  local p = t.p or 0
  if t.k == "line" then
    if t.on then
      g.setColor(0.75, 0.1, 0.08, 0.85)
      g.setLineWidth(t.w or 8)
      g.line(t.x1, t.y1, t.x2, t.y2)
      g.setColor(1, 0.92, 0.7, 0.95)
      g.setLineWidth((t.w or 8) * 0.35)
      g.line(t.x1, t.y1, t.x2, t.y2)
    else
      local a = 0.3 + 0.5 * p
      if t.lock then a = 0.55 + 0.45 * math.abs(math.sin(time * 30)) end
      g.setColor(0.8, 0.05, 0.08, a)
      g.setLineWidth(1.5 + p * 2 + (t.w or 0) * 0.12 * p)
      g.line(t.x1, t.y1, t.x2, t.y2)
    end
  elseif t.k == "rect" then
    if t.on then
      g.setColor(0.55, 0.06, 0.06, 0.55)
      g.rectangle("fill", t.x, t.y, t.w, t.h)
      g.setColor(0.08, 0.05, 0.05, 1)
      for sx = t.x + 6, t.x + t.w - 6, 16 do
        g.polygon("fill", sx - 7, t.y + t.h, sx, t.y + 4, sx + 7, t.y + t.h)
      end
    else
      local blink = t.lock and math.floor(time * 20) % 2 == 0
      g.setColor(0.8, 0.05, 0.08, 0.2 + 0.15 * p)
      g.rectangle("fill", t.x, t.y, t.w, t.h)
      g.setColor(0.8, 0.08, 0.1, 0.35 * p)
      g.rectangle("fill", t.x, t.y + t.h * (1 - p), t.w, t.h * p)
      g.setColor(0.7, 0.04, 0.06, blink and 1 or (0.7 + 0.3 * p))
      g.setLineWidth(3)
      g.rectangle("line", t.x, t.y, t.w, t.h)
    end
  elseif t.k == "circle" then
    g.setColor(0.8, 0.05, 0.08, 0.15 + 0.25 * p)
    g.circle("fill", t.x, t.y, t.r)
    g.setColor(0.75, 0.08, 0.1, 0.9)
    g.setLineWidth(2)
    g.circle("line", t.x, t.y, math.max(1, t.r * p))
  end
  g.setLineWidth(1)
end

-- Backdrops: each Canto paints its own world behind the play field.
local function skyGradient(g, sky)
  for i = 0, 71 do
    local t = i / 71
    local a, b, k
    if t < 0.55 then a, b, k = sky[1], sky[2], t / 0.55 else a, b, k = sky[2], sky[3], (t - 0.55) / 0.45 end
    g.setColor(U.lerp(a[1], b[1], k), U.lerp(a[2], b[2], k), U.lerp(a[3], b[3], k))
    g.rectangle("fill", 0, i * 10, SW, 11)
  end
end

function Game:drawSkyline()
  local g = love.graphics
  local biome = self.level.biome
  for _, d in ipairs(self.level.decor) do
    local x = d.x - self.cam.x * d.p
    if x > -180 and x < SW + 20 then
      local far = d.p < 0.3
      local c = far and {0.4, 0.36, 0.44} or {0.24, 0.17, 0.15}
      if biome == "cantiere" then c = far and {0.55, 0.6, 0.7} or {0.36, 0.3, 0.27} end
      if biome == "laguna" then c = far and {0.45, 0.33, 0.42} or {0.27, 0.14, 0.15} end
      g.setColor(c)
      local base = SH - (far and 60 or 0)
      if biome == "laguna" then base = SH - (far and 120 or 90) end
      local w, h = d.w, d.h
      if d.kind == "dome" then
        g.rectangle("fill", x, base - h * 0.45, w, h * 0.45)
        if biome == "cantiere" and not far then
          -- the unfinished dome: timber centering ribs instead of a shell
          g.setLineWidth(3)
          for k = 0, 6 do
            local a = math.pi + k * math.pi / 6
            g.line(x + w / 2, base - h * 0.45, x + w / 2 + math.cos(a) * w * 0.36, base - h * 0.45 + math.sin(a) * w * 0.36)
          end
          g.arc("line", "open", x + w / 2, base - h * 0.45, w * 0.36, math.pi, 2 * math.pi)
          g.setLineWidth(1)
        else
          g.arc("fill", "pie", x + w / 2, base - h * 0.45, w * 0.36, math.pi, 2 * math.pi)
          g.rectangle("fill", x + w / 2 - 4, base - h * 0.45 - w * 0.36 - 12, 8, 14)
          g.rectangle("fill", x + w / 2 - 1, base - h * 0.45 - w * 0.36 - 22, 2, 10)
        end
      elseif d.kind == "cypress" then
        g.setColor(far and {0.32, 0.36, 0.36} or {0.12, 0.16, 0.12})
        g.ellipse("fill", x + w / 2, base - h / 2, w / 2, h / 2)
      elseif d.kind == "campanile" then
        g.rectangle("fill", x, base - h, w, h)
        g.polygon("fill", x - 2, base - h, x + w + 2, base - h, x + w / 2, base - h - w * 1.2)
        g.setColor(far and {0.55, 0.47, 0.45} or {0.85, 0.6, 0.3})
        g.rectangle("fill", x + w * 0.3, base - h + 10, w * 0.4, 14)
      elseif d.kind == "tower" then
        g.rectangle("fill", x, base - h, w, h)
        for k = 0, 2 do g.rectangle("fill", x - 2 + k * (w / 2.5), base - h - 8, w / 4, 8) end
      elseif d.kind == "crane" then
        -- treadwheel crane
        g.setLineWidth(4)
        g.line(x + w * 0.2, base, x + w * 0.35, base - h)
        g.line(x + w * 0.5, base, x + w * 0.35, base - h)
        g.line(x + w * 0.35, base - h, x + w, base - h + 30)
        g.setLineWidth(1)
        g.line(x + w, base - h + 30, x + w, base - h * 0.4)
        g.circle("line", x + w * 0.35, base - 30, 24)
      elseif d.kind == "palazzo" then
        -- Venetian gothic facade with pointed windows
        g.rectangle("fill", x, base - h, w, h)
        g.setColor(far and {0.55, 0.42, 0.48} or {0.9, 0.62, 0.32})
        for wx = x + 10, x + w - 18, 18 do
          for wy = base - h + 16, base - 40, 34 do
            if d.lit or far then
              g.rectangle("fill", wx, wy + 4, 8, 14)
              g.polygon("fill", wx, wy + 4, wx + 8, wy + 4, wx + 4, wy - 2)
            end
          end
        end
      else
        g.rectangle("fill", x, base - h, w, h)
        g.polygon("fill", x - 6, base - h, x + w + 6, base - h, x + w / 2, base - h - 22)
      end
      if d.lit and not far and d.kind ~= "cypress" and d.kind ~= "palazzo" and d.kind ~= "crane" then
        g.setColor(1, 0.72, 0.32, 0.85)
        local wx, wy = x + w * 0.35, base - h * 0.6
        g.rectangle("fill", wx, wy, 5, 8)
        g.arc("fill", "pie", wx + 2.5, wy, 2.5, math.pi, 2 * math.pi)
      end
    end
  end
end

function Game:drawBackground()
  local g = love.graphics
  local L = self.level
  local st = L.st
  local cam, t = self.cam.x, self.time
  if st.id == "catacombe" then
    g.setColor(0.09, 0.065, 0.055)
    g.rectangle("fill", 0, 0, SW, SH)
    -- receding arcades of bone niches
    for layer = 1, 2 do
      local p = layer == 1 and 0.2 or 0.45
      local span = layer == 1 and 180 or 260
      local off = -(cam * p) % span
      for x = off - span, SW + span, span do
        local base = SH
        local pc = layer == 1 and {0.13, 0.095, 0.08} or {0.17, 0.12, 0.1}
        g.setColor(pc)
        g.rectangle("fill", x, 0, span * 0.22, base)
        g.setColor(layer == 1 and {0.06, 0.045, 0.04} or {0.08, 0.06, 0.05})
        local nx, nw = x + span * 0.3, span * 0.6
        g.rectangle("fill", nx, 210, nw, base - 210)
        g.arc("fill", "pie", nx + nw / 2, 210, nw / 2, math.pi, 2 * math.pi)
        if layer == 2 then
          for row = 0, 4 do
            for k = 0, 4 do
              local sx, sy = nx + 14 + k * (nw - 28) / 4, 260 + row * 70
              g.setColor(0.42, 0.38, 0.32)
              g.circle("fill", sx, sy, 7)
              g.setColor(0.08, 0.06, 0.05)
              g.circle("fill", sx - 2.5, sy - 1, 1.8)
              g.circle("fill", sx + 2.5, sy - 1, 1.8)
            end
          end
        end
      end
    end
    return
  elseif st.id == "palazzo" then
    g.setColor(0.33, 0.08, 0.08)
    g.rectangle("fill", 0, 0, SW, SH)
    -- damask
    local off = -(cam * 0.25) % 48
    g.setColor(0.4, 0.11, 0.1)
    for x = off - 48, SW, 48 do
      for y = 0, SH, 48 do
        g.polygon("fill", x + 24, y + 8, x + 34, y + 24, x + 24, y + 40, x + 14, y + 24)
      end
    end
    -- pilasters, windows and paintings
    local span = 320
    local o2 = -(cam * 0.4) % span
    for x = o2 - span, SW + span, span do
      g.setColor(0.72, 0.6, 0.38)
      g.rectangle("fill", x, 0, 26, SH)
      g.setColor(0.55, 0.43, 0.25)
      g.rectangle("fill", x - 6, 120, 38, 14)
      local wx = x + 90
      g.setColor(0.12, 0.14, 0.28)
      g.rectangle("fill", wx, 180, 120, 300)
      g.arc("fill", "pie", wx + 60, 180, 60, math.pi, 2 * math.pi)
      g.setColor(0.95, 0.92, 0.8)
      g.circle("fill", wx + 80, 170, 12)
      g.setColor(D.gold)
      g.setLineWidth(4)
      g.rectangle("line", wx, 180, 120, 300)
      g.arc("line", "open", wx + 60, 180, 60, math.pi, 2 * math.pi)
      g.line(wx + 60, 120, wx + 60, 480)
      g.line(wx, 330, wx + 120, 330)
      g.setLineWidth(1)
    end
    return
  end

  skyGradient(g, st.sky)
  local sunY = st.id == "cantiere" and 180 or 470
  local sx = 930 - cam * 0.015
  g.setBlendMode("add")
  local glow = st.id == "cantiere" and 0.35 or 1
  for k = 1, 5 do
    g.setColor(0.07 * glow, 0.05 * glow, 0.018 * glow)
    g.circle("fill", sx, sunY, 40 + k * 22)
  end
  g.setBlendMode("alpha")
  g.setColor(1, 0.94, 0.75)
  g.circle("fill", sx, sunY, 42)
  for _, c in ipairs(self.clouds) do
    local cx = (c.x - cam * c.p - t * 6 * c.s) % 2400 - 400
    g.setColor(1, 0.95, 0.86, st.id == "cantiere" and 0.45 or 0.22)
    g.ellipse("fill", cx, c.y, 90 * c.s, 18 * c.s)
    g.ellipse("fill", cx + 40 * c.s, c.y - 10 * c.s, 60 * c.s, 16 * c.s)
    g.ellipse("fill", cx - 50 * c.s, c.y + 4 * c.s, 50 * c.s, 12 * c.s)
  end
  if st.id ~= "laguna" then
    local hx = cam * 0.06
    g.setColor(st.id == "cantiere" and {0.6, 0.66, 0.62} or {0.56, 0.5, 0.52})
    for x = 0, SW, 4 do
      local wx = x + hx
      local h = 120 + math.sin(wx * 0.004) * 40 + math.sin(wx * 0.011 + 1.3) * 18
      g.rectangle("fill", x, SH - h, 5, h)
    end
  end
  self:drawSkyline()
  if st.id == "laguna" then
    -- open lagoon water behind everything
    g.setColor(0.2, 0.3, 0.4)
    g.rectangle("fill", 0, SH - 95, SW, 95)
    g.setColor(0.95, 0.7, 0.5, 0.35)
    for i = 0, 12 do
      local y = SH - 90 + i * 7
      local o = math.sin(t * 1.5 + i) * 30
      g.rectangle("fill", sx - 60 + o - i * 3, y, 120 + i * 6, 2)
    end
  end
end

-- Masonry, columns, spikes and scaffolds, tinted by the Canto's stone.
function Game:drawLevel()
  local g = love.graphics
  local L, T = self.level, self.level.TILE
  local st = L.st
  local stone, cornice = st.stone, st.cornice
  local marbleTop = st.id == "palazzo"
  local c1 = math.max(1, math.floor(self.cam.x / T))
  local c2 = math.min(L.W, c1 + math.ceil(SW / T) + 2)
  if st.water then
    -- canal water in front of the backdrop, behind the stonework
    local wy = (L.H - 2.4) * T
    g.setColor(0.16, 0.27, 0.33)
    g.rectangle("fill", self.cam.x - 20, wy, SW + 40, SH)
    g.setColor(0.5, 0.65, 0.7, 0.45)
    for i = 0, 3 do
      local y = wy + 6 + i * 14
      for x = math.floor(self.cam.x / 64) * 64, self.cam.x + SW, 64 do
        g.rectangle("fill", x + math.sin(self.time * 2 + x * 0.05 + i) * 12, y, 26, 2)
      end
    end
  end
  for c = c1, c2 do
    local col = L.tiles[c]
    local px = (c - 1) * T
    local arena = L.arenaX and px >= L.arenaX - T
    local gate = c == L.gateCol and L.gateClosed
    local depth = 0
    for r = 1, L.H do
      local t = col[r]
      local py = (r - 1) * T
      if t == 1 then
        if gate then
          g.setColor(0.13, 0.12, 0.13)
          for bx = 3, T - 3, 9 do g.rectangle("fill", px + bx, py, 4, T) end
          g.rectangle("fill", px, py + 12, T, 4)
        else
          local above = col[r - 1] or 0
          local top = above ~= 1 and above ~= 3
          local under = (col[r + 1] or 0) == 0 and r < L.H
          if top then depth = 0 else depth = depth + 1 end
          local shade = math.max(0.35, 1 - depth * 0.11)
          if st.ceiling and r < 8 then shade = 0.55 end
          local v = ((c * 7 + r * 13) % 5) * 0.012
          if (arena or marbleTop) and top then
            if (c + r) % 2 == 0 then g.setColor(0.9, 0.87, 0.8) else g.setColor(0.58, 0.24, 0.2) end
            g.rectangle("fill", px, py, T, T)
            g.setColor(0.3, 0.22, 0.18, 0.5)
            g.rectangle("fill", px, py + T - 3, T, 3)
          else
            g.setColor((stone[1] + v) * shade, (stone[2] + v) * shade, (stone[3] + v) * shade)
            g.rectangle("fill", px, py, T, T)
            g.setColor(stone[1] * 0.48 * shade, stone[2] * 0.45 * shade, stone[3] * 0.44 * shade)
            g.rectangle("fill", px, py + 15, T, 2)
            g.rectangle("fill", px + ((c + r) % 2 == 0 and 0 or 16), py, 2, 15)
            g.rectangle("fill", px + ((c + r) % 2 == 0 and 16 or 0), py + 17, 2, 15)
            if top and not (st.ceiling and r == 1) then
              g.setColor(cornice)
              g.rectangle("fill", px, py, T, 6)
              g.setColor(stone[1] * 0.55, stone[2] * 0.5, stone[3] * 0.48)
              g.rectangle("fill", px, py + 6, T, 2)
            end
            if under and st.ceiling then
              g.setColor(0.05, 0.035, 0.03, 0.7)
              g.rectangle("fill", px, py + T - 4, T, 4)
            end
          end
        end
      elseif t == 3 then
        g.setColor(stone[1] * 0.5, stone[2] * 0.48, stone[3] * 0.46)
        g.rectangle("fill", px, py + 18, T, T - 18)
        g.setColor(0.62, 0.62, 0.66)
        for k = 0, 3 do
          local sx = px + 4 + k * 8
          g.polygon("fill", sx - 4, py + 20, sx, py + 2, sx + 4, py + 20)
        end
        g.setColor(0.6, 0.1, 0.1, 0.8)
        for k = 0, 3 do g.rectangle("fill", px + 3 + k * 8, py + 3, 2, 3) end
      elseif t == 4 then
        local top = (col[r - 1] or 0) ~= 4
        if st.water then
          -- striped Venetian mooring post
          g.setColor(((r % 2 == 0) and {0.92, 0.88, 0.8}) or {0.2, 0.3, 0.55})
          g.rectangle("fill", px + 6, py, T - 12, T)
          if top then
            g.setColor(0.7, 0.55, 0.3)
            g.rectangle("fill", px + 2, py, T - 4, 6)
          end
        else
          -- fluted marble column with a gilded capital
          g.setColor(0.86, 0.84, 0.78)
          g.rectangle("fill", px + 4, py, T - 8, T)
          g.setColor(0.7, 0.68, 0.62)
          for k = 0, 3 do g.rectangle("fill", px + 8 + k * 5, py, 1.5, T) end
          if top then
            g.setColor(D.gold)
            g.rectangle("fill", px, py, T, 7)
            g.setColor(0.92, 0.9, 0.84)
            g.rectangle("fill", px + 2, py + 7, T - 4, 3)
          end
        end
      elseif t == 2 then
        if marbleTop then
          g.setColor(0.9, 0.87, 0.8)
          g.rectangle("fill", px, py, T, 7)
          g.setColor(D.gold)
          g.rectangle("fill", px, py + 7, T, 2)
          for bx = 4, T - 4, 9 do g.rectangle("fill", px + bx, py + 9, 3, 9) end
        else
          g.setColor(0.52, 0.34, 0.18)
          g.rectangle("fill", px, py, T, 8)
          g.setColor(0.36, 0.22, 0.11)
          g.rectangle("fill", px, py + 6, T, 2)
          g.rectangle("fill", px + 6, py + 3, 10, 1)
          if c % 2 == 0 then
            g.setColor(0.4, 0.26, 0.13)
            g.rectangle("fill", px + 13, py + 8, 6, 12)
          end
        end
      else
        depth = 0
      end
    end
  end
end

function Game:drawMoversAndProps()
  local g = love.graphics
  local L = self.level
  local x0, x1 = self.cam.x - 200, self.cam.x + SW + 200
  for _, m in ipairs(L.movers) do
    local mx, my = L:moverPos(m)
    if mx > x0 and mx < x1 then
      if m.kind == "gondola" then
        g.setColor(0.08, 0.06, 0.06)
        g.polygon("fill", mx - 10, my - 6, mx + m.w + 10, my - 6, mx + m.w - 6, my + 10, mx + 6, my + 10)
        g.polygon("fill", mx + m.w + 6, my - 6, mx + m.w + 18, my - 22, mx + m.w + 14, my - 4)
        g.setColor(0.75, 0.6, 0.3)
        g.rectangle("fill", mx, my - 2, m.w, 3)
        g.setColor(0.45, 0.3, 0.16)
        g.setLineWidth(2)
        g.line(mx + 10, my - 6, mx - 4, my + 40)
        g.setLineWidth(1)
      elseif m.kind == "lift" then
        g.setColor(0.35, 0.25, 0.15)
        g.setLineWidth(2)
        g.line(mx + 6, my, mx + 6, self.cam.y - 10)
        g.line(mx + m.w - 6, my, mx + m.w - 6, self.cam.y - 10)
        g.setLineWidth(1)
        g.setColor(0.55, 0.37, 0.2)
        g.rectangle("fill", mx, my, m.w, 10)
        g.setColor(0.38, 0.24, 0.12)
        g.rectangle("fill", mx, my + 10, m.w, 4)
      else
        -- gilded chandelier platform
        g.setColor(0.55, 0.43, 0.22)
        g.setLineWidth(2)
        g.line(mx + m.w / 2, my, mx + m.w / 2, self.cam.y - 10)
        g.setLineWidth(1)
        g.setColor(D.gold)
        g.rectangle("fill", mx, my, m.w, 8, 3, 3)
        for k = 0, 4 do
          local cx = mx + 8 + k * (m.w - 16) / 4
          g.setColor(0.96, 0.92, 0.82)
          g.rectangle("fill", cx - 2, my - 10, 4, 10)
          g.setColor(1, 0.75, 0.3)
          g.ellipse("fill", cx, my - 13, 2, 4 + math.sin(self.time * 12 + k))
        end
      end
    end
  end
  for _, tc in ipairs(L.torches) do
    if tc.x > x0 and tc.x < x1 then
      g.setBlendMode("add")
      for k = 1, 4 do
        g.setColor(0.045, 0.025, 0.008)
        g.circle("fill", tc.x, tc.y, 14 + k * 13 + math.sin(self.time * 9 + tc.x) * 2)
      end
      g.setBlendMode("alpha")
      g.setColor(0.3, 0.22, 0.14)
      g.rectangle("fill", tc.x - 3, tc.y, 6, 16)
      g.setColor(1, 0.65, 0.2)
      g.ellipse("fill", tc.x, tc.y - 5, 5, 9 + math.sin(self.time * 14 + tc.x) * 2)
      g.setColor(1, 0.95, 0.7)
      g.ellipse("fill", tc.x, tc.y - 3, 2, 4)
    end
  end
  if L.exitX and L.exitX > x0 and L.exitX < x1 then
    -- the Porta: a gilded archway onto the next Canto
    local x, y = L.exitX, L.exitY
    g.setBlendMode("add")
    g.setColor(0.35, 0.26, 0.08)
    g.circle("fill", x, y - 70, 90 + math.sin(self.time * 2) * 6)
    g.setBlendMode("alpha")
    g.setColor(1, 0.92, 0.65, 0.9)
    g.rectangle("fill", x - 30, y - 110, 60, 110)
    g.arc("fill", "pie", x, y - 110, 30, math.pi, 2 * math.pi)
    g.setColor(0.8, 0.75, 0.66)
    g.rectangle("fill", x - 50, y - 130, 20, 130)
    g.rectangle("fill", x + 30, y - 130, 20, 130)
    g.setColor(D.gold)
    g.setLineWidth(5)
    g.arc("line", "open", x, y - 110, 40, math.pi, 2 * math.pi)
    g.setLineWidth(1)
    g.rectangle("fill", x - 54, y - 136, 28, 8)
    g.rectangle("fill", x + 26, y - 136, 28, 8)
    local nxt = D.stages[L.stage + 1]
    if nxt then
      g.setFont(Fonts.tiny)
      g.setColor(0.25, 0.15, 0.05)
      g.printf(nxt.name, x - 60, y - 60, 120, "center")
    end
  end
end

local function relic(g, x, y, t)
  g.setBlendMode("add")
  g.setColor(0.14, 0.1, 0.03)
  g.circle("fill", x, y, 18 + math.sin(t * 4) * 2)
  g.setBlendMode("alpha")
  g.setColor(GOLD)
  g.circle("fill", x, y, 10)
  g.setColor(0.55, 0.38, 0.12)
  g.circle("line", x, y, 10)
  g.setColor(0.95, 0.85, 0.55)
  g.rectangle("fill", x - 1.5, y - 6, 3, 12)
  g.rectangle("fill", x - 5, y - 2.5, 10, 3)
end

function Game:drawShrinesAndPickups()
  local g = love.graphics
  local L = self.level
  local x0, x1 = self.cam.x - 60, self.cam.x + SW + 60
  local t = self.time
  for _, s in ipairs(L.shrines) do
    if s.x > x0 and s.x < x1 then
      local used = self.usedShrines[s.id]
      -- marble altar with gilded frieze and two candles
      g.setColor(0.88, 0.85, 0.78)
      g.rectangle("fill", s.x - 22, s.y - 30, 44, 30)
      g.setColor(0.75, 0.7, 0.62)
      g.rectangle("fill", s.x - 26, s.y - 34, 52, 6)
      g.rectangle("fill", s.x - 24, s.y - 4, 48, 4)
      g.setColor(GOLD)
      g.rectangle("fill", s.x - 18, s.y - 22, 36, 3)
      g.rectangle("fill", s.x - 2, s.y - 19, 4, 12)
      for _, ox in ipairs({-16, 16}) do
        g.setColor(0.95, 0.92, 0.82)
        g.rectangle("fill", s.x + ox - 2, s.y - 46, 4, 12)
        if not used then
          local fl = math.sin(t * 11 + ox) * 1.2
          g.setColor(1, 0.75, 0.3)
          g.ellipse("fill", s.x + ox + fl * 0.3, s.y - 50, 2.5, 5 + fl)
        end
      end
      if not used then
        g.setBlendMode("add")
        g.setColor(0.12, 0.08, 0.02)
        g.circle("fill", s.x, s.y - 50, 30)
        g.setBlendMode("alpha")
        g.setColor(1, 0.85, 0.4, 0.8 + math.sin(t * 3) * 0.2)
        g.setLineWidth(3)
        g.arc("line", "open", s.x, s.y - 46, 26, math.pi, 2 * math.pi)
        g.setLineWidth(1)
      end
    end
  end
  local me = self.me
  for _, pk in ipairs(L.pickups) do
    if not pk.taken and pk.x > x0 and pk.x < x1 then
      local bob = math.sin(t * 3 + pk.id) * 4
      local x, y = pk.x, pk.y + bob
      local label
      if pk.kind == "weapon" then
        g.setBlendMode("add")
        g.setColor(0.14, 0.1, 0.03)
        g.circle("fill", x, y, 22)
        g.setBlendMode("alpha")
        local w = D.weapons[pk.item]
        Player.drawWeapon(pk.item, x - math.cos(-1.2) * w.len * 0.45, y - math.sin(-1.2) * w.len * 0.45, -1.2, 0)
        label = w.name
      elseif pk.kind == "skill" then
        relic(g, x, y, t)
        label = "Relic: " .. D.skills[pk.item].name
      else
        g.setColor(0.55, 0.1, 0.12)
        g.circle("fill", x, y + 3, 7)
        g.rectangle("fill", x - 3, y - 9, 6, 8)
        g.setColor(0.6, 0.45, 0.3)
        g.rectangle("fill", x - 3, y - 11, 6, 3)
        g.setColor(1, 0.7, 0.7, 0.6)
        g.circle("fill", x - 2, y + 1, 2)
      end
      if label and U.dist(me:cx(), me:cy(), x, y) < 150 then
        g.setFont(Fonts.tiny)
        local tw = Fonts.tiny:getWidth(label) + 14
        panel(x - tw / 2, y - 48, tw, 22, 0.9)
        g.setColor(INK)
        g.printf(label, x - 100, y - 45, 200, "center")
      end
    end
  end
end

function Game:drawDarkness()
  local g = love.graphics
  local dx, camx = self.darkX, self.cam.x
  if dx < camx - 60 then return end
  local t = self.time
  local top, bot = self.cam.y - 20, self.cam.y + SH + 20
  -- smoky sfumato edge
  for i = 1, 5 do
    g.setColor(0.06, 0.03, 0.03, 0.14)
    g.rectangle("fill", dx - 40, top, 40 + i * 24, bot - top)
  end
  g.setColor(0, 0, 0, 1)
  g.rectangle("fill", camx - 100, top, math.max(0, dx - 30 - (camx - 100)), bot - top)
  local step = 24
  for y = top, bot, step do
    local o1 = math.sin(y * 0.031 + t * 2.7) * 16 + math.sin(y * 0.083 - t * 4.1) * 9
    local y2 = y + step
    local o2 = math.sin(y2 * 0.031 + t * 2.7) * 16 + math.sin(y2 * 0.083 - t * 4.1) * 9
    g.polygon("fill", dx - 31, y, dx + o1, y, dx + o2, y2, dx - 31, y2)
  end
  g.setLineWidth(3)
  for i = 1, 9 do
    local y = top + (i / 10) * (bot - top) + math.sin(t + i) * 20
    local len = 50 + math.sin(t * 2 + i * 2.1) * 30
    g.line(dx, y, dx + len * 0.6, y + math.sin(t * 3 + i) * 12, dx + len, y + math.sin(t * 2.2 + i) * 18)
  end
  g.setLineWidth(1)
  -- embers drifting off the edge
  for i = 1, 14 do
    local k = (t * 0.35 + i * 0.137) % 1
    local ex = dx + 10 + k * 90 + math.sin(i * 4.1 + t) * 10
    local ey = top + ((i * 97) % (bot - top)) - k * 80
    g.setColor(1, 0.45, 0.12, (1 - k) * 0.8)
    g.rectangle("fill", ex, ey, 2, 2)
  end
  for i = 1, 6 do
    local ex = dx - 90 - ((i * 137) % 280)
    local ey = top + 90 + ((i * 211) % 520)
    if math.sin(t * 0.8 + i * 3) > -0.85 and ex > camx then
      g.setColor(0.95, 0.35, 0.1, 0.8)
      g.ellipse("fill", ex, ey, 6, 2.5)
      g.ellipse("fill", ex + 18, ey, 6, 2.5)
    end
  end
end

function Game:draw()
  local g = love.graphics
  self:drawBackground()
  g.push()
  local sh = self.cam.shake
  local ox, oy = (love.math.random() - 0.5) * sh, (love.math.random() - 0.5) * sh
  g.translate(-math.floor(self.cam.x + ox), -math.floor(self.cam.y + oy))

  self:drawLevel()
  self:drawMoversAndProps()
  self:drawShrinesAndPickups()
  for _, e in ipairs(self.enemies) do if e.tele then drawTele(e.tele, self.time) end end
  if self.boss then for _, t in ipairs(self.boss.teles or {}) do drawTele(t, self.time) end end
  for _, e in ipairs(self.enemies) do E.draw(e, self.time) end
  if self.boss then self.boss:draw(self, self.time) end
  for _, p in ipairs(self.playerList) do if not p.isLocal then p:draw(self) end end
  self.me:draw(self)

  for _, b in ipairs(self.bullets) do
    local bd = D.bolts[b.w]
    g.setColor(bd.color)
    if bd.trail then
      g.setLineWidth(3)
      g.line(b.x - b.vx * 0.02, b.y - b.vy * 0.02, b.x, b.y)
      g.setLineWidth(1)
    end
    g.circle("fill", b.x, b.y, b.size)
  end
  for _, s in ipairs(self.eshots) do
    g.setColor(0.55, 0.05, 0.08, 0.35)
    g.circle("fill", s.x, s.y, s.r + 5)
    g.setColor(0.08, 0.04, 0.04)
    g.circle("fill", s.x, s.y, s.r)
    g.setColor(0.9, 0.15, 0.12)
    g.setLineWidth(2)
    g.circle("line", s.x, s.y, s.r)
    g.setLineWidth(1)
    g.setColor(1, 0.75, 0.4)
    g.circle("fill", s.x, s.y, s.r * 0.35)
  end
  for _, f in ipairs(self.fxList) do
    local a = f.life / f.max
    if f.k == "p" then
      g.setColor(f.c[1], f.c[2], f.c[3], a)
      g.rectangle("fill", f.x - f.size / 2, f.y - f.size / 2, f.size, f.size)
    elseif f.k == "ring" then
      g.setColor(f.c[1], f.c[2], f.c[3], a)
      g.setLineWidth(3)
      g.circle("line", f.x, f.y, f.r * (1.15 - a * 0.5))
      g.setLineWidth(1)
    elseif f.k == "rect" then
      g.setColor(f.c[1], f.c[2], f.c[3], a * 0.8)
      g.rectangle("fill", f.x, f.y, f.w, f.h)
    elseif f.k == "text" then
      g.setFont(f.small and Fonts.tiny or Fonts.small)
      g.setColor(0.1, 0.06, 0.03, a * 0.8)
      g.printf(f.text, f.x - 99, f.y + 1, 200, "center")
      g.setColor(f.c[1], f.c[2], f.c[3], a)
      g.printf(f.text, f.x - 100, f.y, 200, "center")
    end
  end
  self:drawDarkness()
  g.pop()

  if self.flashT then
    g.setColor(1, 0.95, 0.8, self.flashT * 1.6)
    g.rectangle("fill", 0, 0, SW, SH)
  end
  if self.level.st.interior then
    -- candlelit vignette indoors
    for i = 0, 5 do
      g.setColor(0.02, 0.01, 0.01, 0.07)
      g.rectangle("fill", 0, 0, SW, 40 - i * 6)
      g.rectangle("fill", 0, SH - 40 + i * 6, SW, 40)
    end
  end
  self:drawHUD()
  if self.fadeIn then
    g.setColor(0.02, 0.01, 0.01, U.clamp(self.fadeIn, 0, 1))
    g.rectangle("fill", 0, 0, SW, SH)
  end
end

function Game:drawHUD()
  local g = love.graphics
  local p = self.me
  local L = self.level

  local gapPx = p:cx() - self.darkX
  if p.alive and gapPx < 420 then
    local k = U.clamp(1 - gapPx / 420, 0, 1)
    for i = 0, 7 do
      g.setColor(0.05, 0.01, 0.01, k * 0.1 * (8 - i))
      g.rectangle("fill", i * 18, 0, 18, SH)
    end
  end

  -- status panel
  panel(14, 14, 290, 112)
  g.setColor(0.35, 0.22, 0.15)
  g.rectangle("fill", 26, 26, 266, 16, 3, 3)
  g.setColor(CRIMSON)
  g.rectangle("fill", 26, 26, 266 * U.clamp(p.hp / p.maxHp, 0, 1), 16, 3, 3)
  g.setFont(Fonts.tiny)
  g.setColor(1, 0.95, 0.85)
  g.print(string.format("%d / %d", math.ceil(p.hp), p.maxHp), 32, 26)

  local w = D.weapons[p.weapon]
  g.setFont(Fonts.small)
  g.setColor(INK)
  g.print(w.name, 26, 46)
  for i = 1, w.combo do
    local lit = p.comboTimer > 0 and i <= p.comboIdx
    g.setColor(lit and CRIMSON or {0.6, 0.5, 0.38})
    g.circle(lit and "fill" or "line", 200 + i * 14, 57, 4.5)
  end
  g.setFont(Fonts.tiny)
  local ready = p.parryCd <= 0
  g.setColor(ready and {0.55, 0.38, 0.1} or {0.55, 0.5, 0.45})
  g.print(p.riposteT > 0 and "RIPOSTE READY" or (ready and "Parry: RMB / F" or "Parry recovering"), 26, 70)

  local sk = D.skills[p.skill]
  local maxCd = sk.cd * p.stats.cd
  g.setColor(0.6, 0.55, 0.45)
  g.rectangle("fill", 26, 94, 266, 18, 3, 3)
  g.setColor(D.lapis)
  g.rectangle("fill", 26, 94, 266 * (1 - U.clamp(p.skillCd / maxCd, 0, 1)), 18, 3, 3)
  g.setColor(1, 0.96, 0.88)
  g.print("Shift / E: " .. sk.name .. (p.skillCd <= 0 and "   ready" or ""), 32, 95)

  if #p.perks > 0 then
    local names = {}
    for _, id in ipairs(p.perks) do
      for _, pk in ipairs(D.perks) do if pk.id == id then names[#names + 1] = pk.name end end
    end
    local txt = table.concat(names, " · ")
    local tw = math.min(600, Fonts.tiny:getWidth(txt) + 20)
    panel(14, 132, tw, 24, 0.9)
    g.setColor(INK)
    g.printf(txt, 24, 136, tw - 20, "left")
  end

  -- journey map
  local bx, bw = SW / 2 - 250, 500
  local total = L.mapEnd
  panel(bx - 14, 10, bw + 28, 50, 0.95)
  g.setColor(0.6, 0.5, 0.36)
  g.rectangle("fill", bx, 23, bw, 4)
  g.setColor(0.05, 0.03, 0.02)
  g.rectangle("fill", bx, 19, bw * U.clamp(self.darkX / total, 0, 1), 12)
  g.setColor(GOLD)
  for _, s in ipairs(L.shrines) do
    local sx = bx + bw * s.x / total
    g.rectangle("fill", sx - 1, 17, 3, 15)
    g.rectangle("fill", sx - 4, 21, 9, 3)
  end
  if L.arenaX then
    g.setColor(CRIMSON)
    g.rectangle("fill", bx + bw * L.arenaX / total, 18, bw * (L.arenaEndX - L.arenaX) / total, 14)
  else
    g.setColor(INK)
    g.rectangle("fill", bx + bw - 6, 15, 8, 17)
    g.arc("fill", "pie", bx + bw - 2, 15, 4, math.pi, 2 * math.pi)
  end
  g.setFont(Fonts.tiny)
  g.setColor(INK)
  local st = D.stages[self.stage]
  g.printf(st.name .. " · " .. st.title, bx - 14, 36, bw + 28, "center")
  for _, q in ipairs(self.playerList) do
    if q.alive then
      g.setColor(q.color)
      g.circle("fill", bx + bw * U.clamp(q:cx() / total, 0, 1), 25, 5)
      g.setColor(INK)
      g.circle("line", bx + bw * U.clamp(q:cx() / total, 0, 1), 25, 5)
    end
  end

  if self.boss and self.boss.hp then
    local b = self.boss
    local w2 = 640
    panel(SW / 2 - w2 / 2 - 14, SH - 66, w2 + 28, 54)
    g.setColor(0.35, 0.22, 0.15)
    g.rectangle("fill", SW / 2 - w2 / 2, SH - 34, w2, 12, 3, 3)
    g.setColor(b.phase == 2 and {0.8, 0.12, 0.08} or CRIMSON)
    g.rectangle("fill", SW / 2 - w2 / 2, SH - 34, w2 * U.clamp(b.hp / b.maxHp, 0, 1), 12, 3, 3)
    g.setFont(Fonts.cinzel)
    g.setColor(INK)
    g.printf(b.state == "stagger" and "IL DIVORATORE - STAGGERED" or "IL DIVORATORE", SW / 2 - w2 / 2, SH - 60, w2, "center")
  end

  if self.banner and not self.perkChoice then
    g.setFont(Fonts.big)
    local a = math.min(1, self.banner.t)
    g.setColor(0.08, 0.04, 0.02, 0.75 * a)
    g.printf(self.banner.text, 3, 183, SW, "center")
    g.setColor(1, 0.85, 0.45, a)
    g.printf(self.banner.text, 0, 180, SW, "center")
    if self.banner.sub then
      g.setFont(Fonts.med)
      g.setColor(0.08, 0.04, 0.02, 0.75 * a)
      g.printf(self.banner.sub, 2, 236, SW, "center")
      g.setColor(1, 0.95, 0.85, a)
      g.printf(self.banner.sub, 0, 234, SW, "center")
    end
  end

  if self.perkChoice then
    g.setColor(0.05, 0.03, 0.02, 0.7)
    g.rectangle("fill", 0, 0, SW, SH)
    g.setFont(Fonts.big)
    g.setColor(1, 0.85, 0.45)
    g.printf("The altar grants a virtue", 0, 170, SW, "center")
    local mx, my = love.mouse.getPosition()
    local n = #self.perkChoice.options
    for i, perk in ipairs(self.perkChoice.options) do
      local x, y, w3, h = self:perkCardRect(i, n)
      local hot = mx >= x and mx <= x + w3 and my >= y and my <= y + h
      panel(x, y - (hot and 6 or 0), w3, h)
      y = y - (hot and 6 or 0)
      g.setFont(Fonts.cinzel)
      g.setColor(hot and CRIMSON or INK)
      g.printf(perk.name, x + 10, y + 34, w3 - 20, "center")
      g.setColor(GOLD)
      g.rectangle("fill", x + w3 / 2 - 40, y + 72, 80, 2)
      g.setFont(Fonts.small)
      g.setColor(INK)
      g.printf(perk.desc, x + 24, y + 88, w3 - 48, "center")
      g.setFont(Fonts.tiny)
      g.setColor(0.5, 0.4, 0.28)
      g.printf("[" .. i .. "]", x, y + h - 30, w3, "center")
    end
  end

  if self.paused or self.menuOpen then
    g.setColor(0.05, 0.03, 0.02, 0.65)
    g.rectangle("fill", 0, 0, SW, SH)
    panel(SW / 2 - 240, 230, 480, 150)
    g.setFont(Fonts.big)
    g.setColor(INK)
    g.printf(self.multiplayer and "Menu" or "Paused", 0, 256, SW, "center")
    g.setFont(Fonts.med)
    g.printf("Esc - resume      Q - quit to title", 0, 320, SW, "center")
  end

  do
    local mx, my = love.mouse.getPosition()
    g.setColor(0.1, 0.06, 0.03, 0.8)
    g.setLineWidth(3)
    g.circle("line", mx, my, 8)
    g.setColor(1, 0.85, 0.45)
    g.setLineWidth(1.5)
    g.circle("line", mx, my, 8)
    g.circle("fill", mx, my, 1.5)
    g.setLineWidth(1)
  end
end

return Game
