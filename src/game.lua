-- World orchestration: darkness, bullets, enemies, boss, pickups, shrines, netcode, rendering.
-- Authority model: the host (or the single player) simulates enemies, the boss, the darkness,
-- enemy projectiles, pickups and everyone's HP. Each machine simulates its own player's movement.
local U = require "src.util"
local D = require "src.data"
local Level = require "src.level"
local Player = require "src.player"
local E = require "src.enemies"
local Bosses = require "src.bosses"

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
  local st = g.level.st
  g.banner = {text = st.name .. " · " .. st.title, sub = st.sub, t = 4}
  g.fadeIn = 1
  if g.stage > 1 then g:grantStartingKit(g.stage) end
  return g
end

-- Starting at a later chapter: you arrive with a random weapon and one relic per chapter skipped.
function Game:grantStartingKit(stage)
  local p = self.me
  p:equip({kind = "weapon", item = D.weaponPool[love.math.random(1, #D.weaponPool)]})
  for _ = 1, stage - 1 do
    local opts = self:rollPerks(1, true)
    if opts[1] then p:addRelic(opts[1].id) end
  end
end

-- Advance the whole party to chapter n. Weapons, spells, relics, gold and HP carry over.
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
    p.heartUsed, p.echoes = false, {}
  end
  self.cam.x = 0
  local st = L.st
  self.banner = {text = st.name .. " · " .. st.title, sub = st.sub, t = 4}
  self.bossDone, self.shop = false, nil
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
  if self.fadeIn then
    self.fadeIn = self.fadeIn - dt * 1.4
    if self.fadeIn <= 0 then self.fadeIn = nil end
  end
  if not self.multiplayer and (self.perkChoice or self.shop) then return end -- singleplayer pauses on menus
  self.time = self.time + dt
  self.stageTime = self.stageTime + dt
  self.level.clock = self.stageTime
  inp.skillPressed, inp.parryPressed, inp.rollPressed = self.skillPressed, self.parryPressed, self.rollPressed
  self.skillPressed, self.parryPressed, self.rollPressed = false, false, false
  if self.perkChoice or self.shop or self.result then inp.fire, inp.skillPressed, inp.parryPressed, inp.rollPressed = false, false, false, false end

  self.me:updateLocal(dt, self, inp)
  for _, p in ipairs(self.playerList) do if not p.isLocal then p:updateRemote(dt) end end
  self:checkShrines()
  self:checkShops()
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

  for _, e in ipairs(self.enemies) do if not e.dead then E.update(e, dt, self) end end
  -- contact damage: running into a foe's hurtboxes hurts (stunned foes are harmless)
  for _, e in ipairs(self.enemies) do
    local touch = D.enemies[e.kind].touch or 0
    if not e.dead and touch > 0 and e.stun <= 0 then
      for _, p in ipairs(self.playerList) do
        if p.alive and (p.hitCd or 0) <= 0 and p.invuln <= 0 and E.overlapsRect(e, p.x, p.y, p.w, p.h) then
          self:hurtPlayer(p, touch, e, p:cx() < e.x + e.w / 2 and -1 or 1)
        end
      end
    end
  end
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
           and not (pk.lockId == p.id and self.time < (pk.lockT or 0)) and self.time >= (pk.lockAll or 0) then
          self:takePickup(pk, p)
          break
        end
      end
    end
  end

  if not self.boss and not self.bossDone then
    for _, p in ipairs(self.playerList) do
      if p.alive and p.x > L.arenaX + 4 * L.TILE then self:startBoss(); break end
    end
  end
  if L.exitX and self.bossDone then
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
    if D.enemies[e.kind] and D.enemies[e.kind].flyer then e.y = e.y + (e.vy or 0) * dt end
    e.flash = math.max(0, (e.flash or 0) - dt)
    if e.frozen then e.frozen = e.frozen - dt; if e.frozen <= 0 then e.frozen = nil end end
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

function Game:hurtPlayer(p, dmg, src, kx)
  if not p.alive or p.invuln > 0 or (p.hitCd or 0) > 0 then return false end
  if p.parryT > 0 then self:parried(p, src); return false end
  -- Dynamo Heart barrier eats the hit
  if p:hasBarrier() and self.time >= (p.barrierGrace or 0) then
    p.barrierGrace, p.hitCd = self.time + 0.8, 0.6
    if not p.isLocal then p.remoteBarrier = false end
    self:fxEvent({k = "barrier", i = p.id, x = p:cx(), y = p:cy()})
    return false
  end
  if src and src.elite then dmg = dmg * 1.3 end
  p.hitCd = 0.5
  if not kx and src and src.x then
    local sx = src.w and (src.x + src.w / 2) or src.x
    kx = p:cx() < sx and -1 or 1
  end
  self:hurtRaw(p, dmg)
  self:fxEvent({k = "hurt", i = p.id, d = dmg, kx = kx})
  -- Bramble Mail: whoever hurt you gets the thorns
  if src and self:relicsOf(p).thorns then
    if src == self.boss and src.vulnerable and src:vulnerable() then
      self:damageBoss(15)
      self:fxEvent({k = "thorns", x = p:cx(), y = p:cy()})
    elseif src.kind and D.enemies[src.kind] and not src.dead and src.hp then
      self:damageEnemy(src, 25, p.id)
      self:fxEvent({k = "thorns", x = p:cx(), y = p:cy()})
    end
  end
  return true
end

function Game:relicsOf(p)
  if p.isLocal then return p.relics end
  return p.remoteRelics or {}
end

function Game:hurtRaw(p, amt)
  if not p.alive then return end
  p.hp = p.hp - amt
  if p.hp <= 0 then
    if self:relicsOf(p).heart and not p.heartUsed then
      p.hp, p.heartUsed, p.invuln = 1, true, 2
      self:fxEvent({k = "heart", i = p.id, x = p:cx(), y = p:cy()})
      return
    end
    p.hp, p.alive = 0, false
    self:fxEvent({k = "died", i = p.id, x = p:cx(), y = p:cy()})
  end
end

function Game:hurtPlayersInRect(x, y, w, h, dmg, src)
  for _, p in ipairs(self.playerList) do
    if p.alive and U.aabb(x, y, w, h, p.x, p.y, p.w, p.h) then self:hurtPlayer(p, dmg, src, nil) end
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
    if src.onParried then src:onParried(self, p) end
  elseif src and src.kind then
    src.stun, src.tele, src.state = D.parry.stun, nil, "idle"
    src.kbx = (src.x + src.w / 2 > p:cx() and 1 or -1) * 200
  end
  self:fxEvent({k = "parry", i = p.id, x = p:cx(), y = p:cy()})
end

function Game:damageEnemy(e, dmg, owner, quiet)
  if e.dead then return end
  e.hp = e.hp - dmg
  if not quiet then e.flash = 0.08 end
  if e.hp <= 0 then
    e.dead = true
    local cx, cy = e.x + e.w / 2, e.y + e.h / 2
    if e.kind == "sapper" and not e.selfDestruct then
      -- the satchel cooks off among its friends
      self:fxEvent({k = "boom", x = cx, y = cy, r = 80, c = 1})
      for _, o in ipairs(self.enemies) do
        if o ~= e and not o.dead and E.overlapsCircle(o, cx, cy, 80) then self:damageEnemy(o, 30, owner) end
      end
    end
    if e.burn and e.burn.spread then
      for _, o in ipairs(self.enemies) do
        if o ~= e and not o.dead and not o.burn and E.overlapsCircle(o, cx, cy, 100) then
          o.burn = {t = 3, dps = e.burn.dps, by = e.burn.by, spread = true}
        end
      end
    end
    if e.selfDestruct then return end
    self.kills = self.kills + 1
    local coins = math.floor((D.coinValue[e.kind] or 3) * (e.elite and 3 or 1) * (1 + 0.2 * (self.stage - 1)))
    self:fxEvent({k = "kill", x = cx, y = cy, by = owner, c = coins})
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
    self:fxEvent({k = "banner", text = b.title .. " falls!"})
    self:fxEvent({k = "shake", a = 20})
  end
end

-- Called by a boss when its death throes end.
function Game:bossDefeated()
  local bounty = math.floor(D.bossBounty * (1 + 0.5 * (self.stage - 1)))
  if self.level.st.final then
    self:fxEvent({k = "bounty", c = bounty})
    self:endGame("win")
  else
    self:fxEvent({k = "bossdown", c = bounty})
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
  elseif pk.kind == "gold" then if p.isLocal then self:gainCoins(pk.item, pk.x, pk.y) end
  elseif p.isLocal then p:equip(pk)
  elseif pk.kind == "weapon" then p.remoteWeapon = pk.item end
  self:pickupFx(pk, p)
  if self.net then self.net:broadcast({t = "take", id = pk.id, who = p.id}, true) end
  -- swapping blades leaves your old one on the ground for someone else
  if pk.kind == "weapon" and old ~= pk.item then
    self.dropId = self.dropId + 1
    local drop = {id = self.dropId, kind = "weapon", item = old, x = pk.x, y = pk.y, taken = false, lockId = p.id, lockT = self.time + 1.5, lockAll = self.time + 0.5}
    self:addPickup(drop)
    if self.net then self.net:broadcast({t = "drop", p = drop}, true) end
  end
end

function Game:pickupFx(pk, p)
  local label
  if pk.kind == "weapon" then label = D.weapons[pk.item].name
  elseif pk.kind == "skill" then label = D.skills[pk.item].name
  elseif pk.kind == "gold" then label = "+" .. tostring(pk.item) .. " gold"
  else label = "+20 HP" end
  self:addText(pk.x, pk.y - 20, label, p.color)
  self:addRing(pk.x, pk.y, 30, p.color, 0.35)
end

function Game:startBoss()
  local L = self.level
  self.bossActive = true
  L:setGate(true)
  self.boss = Bosses.new(L.st.boss, self)
  for _, p in ipairs(self.playerList) do
    if p.alive and (p.x < L.arenaX + 8 or p.y < L.arenaY - 14 * L.TILE) then self:teleportPlayer(p, L.arenaX + 60 + p.id * 26, L.arenaY - p.h - 2) end
  end
  self:fxEvent({k = "shake", a = 10})
  self:fxEvent({k = "banner", text = self.boss.title .. " awakens"})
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
    local me = self.me
    if e.by == self.localId and me.alive then
      if me.stats.leech > 0 then self:localEvent("heal", {amt = me.stats.leech}) end
      if me:hasRelic("vampire") and me.hp < me.maxHp then
        self:localEvent("heal", {amt = 3})
        self:addParticles(me:cx(), me:cy(), 5, {0.9, 0.15, 0.2}, 80, 0.3)
      end
      if me:hasRelic("battery") then me.skillCd = math.max(0, me.skillCd - 1.5) end
      if me:hasRelic("momentum") then
        me.rollCd, me.airRolled = 0, false
        me.airJumps = math.min(me.airJumps + 1, me.stats.jumps + 2)
      end
      if me:hasRelic("dynamo") and not me.barrier then
        me.killCharge = me.killCharge + 1
        if me.killCharge >= 8 then
          me.killCharge, me.barrier = 0, true
          self:addRing(me:cx(), me:cy(), 30, D.teal, 0.4)
          self:addText(me:cx(), me.y - 30, "Soul ward ready", D.teal)
        end
      end
    end
    -- gold: the killer takes the purse, allies a share
    if e.c and e.by then
      local amt = e.by == self.localId and e.c or math.floor(e.c / 2)
      if e.by == self.localId and self.me:hasRelic("midas") then amt = math.floor(amt * 1.5 + 0.5) end
      if amt > 0 then self:gainCoins(amt, e.x, e.y) end
    end
  elseif k == "frost" then
    self:addRing(tonumber(e.x) or 0, tonumber(e.y) or 0, 30, {0.6, 0.9, 1}, 0.35)
    self:addParticles(tonumber(e.x) or 0, tonumber(e.y) or 0, 12, {0.75, 0.95, 1}, 160, 0.4)
  elseif k == "thorns" then
    self:addParticles(tonumber(e.x) or 0, tonumber(e.y) or 0, 10, {0.4, 0.75, 0.3}, 200, 0.3)
  elseif k == "bounty" then
    self:gainCoins(tonumber(e.c) or 0, self.me:cx(), self.me.y - 60)
  elseif k == "bossdown" then
    self.level:openExit()
    self.bossActive, self.bossDone, self.boss = false, true, nil
    self.banner = {text = "The portcullis rises", sub = "Step into the waystone to reach the next chapter", t = 3.5}
    self:gainCoins(tonumber(e.c) or 0, self.me:cx(), self.me.y - 60)
    if self.me.alive then
      local opts = self:rollPerks(3)
      self.perkChoice = {options = opts, title = self:offerTitle(opts, "Claim a relic from the fallen")}
    end
  elseif k == "barrier" then
    local p = self.players[e.i]
    if p and p.isLocal then p.barrier, p.killCharge = false, 0 end
    self:addRing(tonumber(e.x) or 0, tonumber(e.y) or 0, 34, D.teal, 0.35)
    self:addText(tonumber(e.x) or 0, (tonumber(e.y) or 0) - 30, "Warded!", D.teal)
  elseif k == "heart" then
    local p = self.players[e.i]
    if p then
      p.heartUsed = true
      if p.isLocal then p.invuln, p.hp = 2, math.max(p.hp, 1) end
      self:addRing(p:cx(), p:cy(), 60, D.signal, 0.6)
      self:addText(p:cx(), p.y - 30, "Reborn!", D.signal)
    end
  elseif k == "execute" then
    self:addText(tonumber(e.x) or 0, (tonumber(e.y) or 0) - 20, "Reaped!", D.signal)
    self:addParticles(tonumber(e.x) or 0, (tonumber(e.y) or 0) + 10, 14, {0.8, 0.1, 0.08}, 240, 0.4)
  elseif k == "arc" then
    if type(e.p) == "table" then
      self.fxList[#self.fxList + 1] = {k = "arc", p = e.p, life = 0.22, max = 0.22, seed = love.math.random() * 100}
    end
  elseif k == "hurt" then
    local p = self.players[e.i]
    if p then
      p.hurt = 0.35
      self:addText(p:cx(), p.y - 8, "-" .. math.floor(e.d or 0), {1, 0.35, 0.35})
      if p.isLocal then
        self.cam.shake = math.max(self.cam.shake, 6)
        if tonumber(e.kx) then p.vx, p.vy = tonumber(e.kx) * 260, math.min(p.vy, -220) end
        if p:hasRelic("deadman") and self.time >= (p.deadmanT or 0) then
          p.deadmanT = self.time + 2.5
          self:firePlayerShot(p, "shock", p:cx(), p:cy(), {0})
        end
      end
    end
  elseif k == "died" then
    local p = self.players[e.i]
    if p then
      p.alive = false
      self:addParticles(e.x or p:cx(), e.y or p:cy(), 30, p.color, 300, 0.8)
      if p.isLocal then
        self.banner = {text = self.multiplayer and "Consumed... an ally can revive you at a shrine" or "Consumed by the Gloom", t = 4}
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
      if p:hasRelic("capacitor") then self:firePlayerShot(p, "shock", p:cx(), p:cy(), {0}) end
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
-- opts: ghost (Echo Servo repeat), spin (Gimbal Harness roll-spin), roulette (borrowed weapon)
function Game:playerSwing(p, wid, x, y, a, idx, mul, reachMul, opts)
  opts = opts or {}
  if opts.ghost then
    self.fxList[#self.fxList + 1] = {k = "ghost", x = x, y = y, a = a, wid = wid, idx = idx, life = 0.18, max = 0.18}
  elseif opts.spin then
    self:addRing(x, y, (D.weapons[wid].reach * 0.8) * (reachMul or 1), {0.7, 0.9, 1}, 0.25)
  else
    p:startSwingFx(wid, a, idx)
  end
  local hit = self:resolveSwing(p, wid, x, y, a, idx, mul, reachMul, opts.spin)
  if self.net then
    local msg = {t = "swing", o = p.id, w = wid, x = x, y = y, a = a, i = idx, dm = mul, rm = reachMul,
                 gh = opts.ghost or nil, sp = opts.spin or nil}
    if self.isHost then self.net:broadcast(msg, true) else self.net:toServer(msg, true) end
  end
  return hit
end

-- A blade lands on an enemy: relic effects (host only) then damage.
function Game:bladeHitsEnemy(p, e, dmg)
  local rel = self:relicsOf(p)
  if rel.execute and e.hp <= e.maxHp * 0.25 then
    dmg = e.hp + 1
    self:fxEvent({k = "execute", x = e.x + e.w / 2, y = e.y})
  end
  if rel.thermal then
    e.burn = {t = 3, dps = math.max(4, dmg * 0.6 / 3), by = p.id, spread = true}
  end
  if rel.frost then
    p.frostCount = (p.frostCount or 0) + 1
    if p.frostCount % 4 == 0 and not e.dead then
      e.stun, e.tele, e.state = math.max(e.stun or 0, 1.2), nil, "idle"
      e.frozen = 1.2
      self:fxEvent({k = "frost", x = e.x + e.w / 2, y = e.y + e.h / 2})
    end
  end
  self:damageEnemy(e, dmg, p.id)
  if rel.arc then
    local x0, y0 = e.x + e.w / 2, e.y + e.h / 2
    local pts, n = {x0, y0}, 0
    for _, o in ipairs(self.enemies) do
      if n >= 2 then break end
      if o ~= e and not o.dead and U.dist(x0, y0, o.x + o.w / 2, o.y + o.h / 2) < 170 then
        n = n + 1
        self:damageEnemy(o, dmg * 0.4, p.id)
        o.stun = math.max(o.stun, 0.25)
        pts[#pts + 1], pts[#pts + 2] = o.x + o.w / 2, o.y + o.h / 2
      end
    end
    if n > 0 then self:fxEvent({k = "arc", p = pts}) end
  end
end

function Game:resolveSwing(p, wid, x, y, a, idx, mul, reachMul, spin)
  local w = D.weapons[wid]
  local finisher = idx == w.combo
  local reach = w.reach * (reachMul or 1)
  local arc = w.arc * (finisher and 1.25 or 1)
  if spin then reach, arc = reach * 0.85, math.pi * 2 end
  local knock = w.knock * (finisher and 1.5 or 1)
  local hitAny = false
  local guardBreak = w.quake and finisher
  for _, e in ipairs(self.enemies) do
    local hx, hy = nil, nil
    if not e.dead then hx, hy = E.arcHit(e, x, y, a, reach, arc) end
    if hx then
      local ecx = e.x + e.w / 2
      local dir = ecx >= x and 1 or -1
      if E.blocks(e, x, y) and not guardBreak then
        -- the riot shield turns the blow aside
        self:addText(hx, e.y - 6, "Blocked", {0.75, 0.78, 0.82}, true)
        self:addParticles(hx, hy, 8, {1, 0.85, 0.5}, 200, 0.2)
        if self.isHost then E.knock(e, dir, 120) end
        if p.isLocal then p.vx = p.vx - dir * 160 end
      else
        local m = mul
        local riposte = (e.stun or 0) > 0
        if riposte then m = m * (w.riposte or 2) end
        local dmg = w.dmg * m
        if self.isHost then
          self:bladeHitsEnemy(p, e, dmg)
          E.knock(e, dir, knock)
          if e.kind == "shield" and guardBreak then e.stun = math.max(e.stun, 1.2) end
          if finisher and not D.enemies[e.kind].heavy then e.stun = math.max(e.stun, 0.35) end
        else
          e.flash = 0.08
        end
        self:addText(hx, e.y - 6, (riposte and "Riposte! " or "") .. math.floor(dmg + 0.5), riposte and D.brass or {1, 0.95, 0.85}, not riposte)
        self:addParticles(hx, hy, 6, {1, 0.85, 0.5}, 160, 0.25)
        hitAny = true
      end
    end
  end
  local b = self.boss
  if b and b:vulnerable() then
    for _, c in ipairs(b:hitCircles()) do
      if inArc(x, y, a, reach, arc, c[1], c[2], c[3]) then
        local dmg = w.dmg * mul * b:damageMul()
        if self.isHost then
          self:damageBoss(dmg)
          if self:relicsOf(p).arc then self:fxEvent({k = "arc", p = {x, y, c[1], c[2]}}) end
        else b.flash = 0.08 end
        local hx, hy = c[1] + (x - c[1]) * 0.5, c[2] + (y - c[2]) * 0.5
        self:addText(hx, hy, tostring(math.floor(dmg + 0.5)), {1, 0.95, 0.85}, true)
        self:addParticles(hx, hy, 6, {1, 0.8, 0.4}, 160, 0.25)
        hitAny = true
        break
      end
    end
  end
  -- blades cut enemy missiles out of the air (Deflector Grid sends them back)
  local deflect = self:relicsOf(p).deflect
  for _, s in ipairs(self.eshots) do
    if not s.dead and inArc(x, y, a, reach + 8, arc, s.x, s.y, s.r) then
      s.dead = true
      self:addParticles(s.x, s.y, 8, {1, 0.85, 0.5}, 180, 0.3)
      if deflect and self.isHost then self:fireHostBolt(p, "reflect", s.x, s.y, a) end
    end
  end
  if w.quake and finisher then
    local qy = y + 14
    self:addRing(x, qy, w.quake, {0.75, 0.62, 0.45}, 0.35)
    self:addParticles(x, qy, 14, {0.5, 0.48, 0.44}, 220, 0.45)
    if self.isHost then
      for _, e in ipairs(self.enemies) do
        if not e.dead and E.overlapsCircle(e, x, qy, w.quake) and not E.arcHit(e, x, y, a, reach, arc) then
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
function Game:firePlayerShot(p, wid, x, y, angles, dm, ghost)
  local msg = {t = "shot", o = p.id, w = wid, x = x, y = y, a = angles, dm = dm or p.stats.dmg, pc = 0, gh = ghost or nil}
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
  local owner = self.players[m.o]
  if owner and not owner.isLocal and w.relic and not m.gh then
    local wd = D.weapons[owner.weapon]
    owner.swing = {a = m.a[1], t = 0, dur = 0.2, idx = 1, wid = owner.weapon, shot = true}
    owner.face = math.cos(m.a[1]) >= 0 and 1 or -1
  end
  for _, a in ipairs(m.a) do
    self.bullets[#self.bullets + 1] = {
      x = m.x, y = m.y, vx = math.cos(a) * w.speed, vy = math.sin(a) * w.speed,
      owner = m.o, w = m.w, dmg = w.dmg * (m.dm or 1), pierce = (w.pierce or 0) + (m.pc or 0),
      life = w.life, bounces = w.bounces or 0, hit = {}, size = w.size, grav = w.gravity, explode = w.explode,
      arm = w.arm, stun = w.stun, a = a, ghost = m.gh and true or nil, relic = w.relic,
    }
  end
end

function Game:updateBullets(dt)
  local L = self.level
  for _, b in ipairs(self.bullets) do
    b.life = b.life - dt
    if b.arm then b.arm = b.arm - dt; if b.arm <= 0 then b.arm = nil end end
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
  if b.arm then return false end
  for _, e in ipairs(self.enemies) do
    if not e.dead and not b.hit[e.id] and E.overlapsCircle(e, b.x, b.y, b.size) then
      if b.explode then self:explode(b); return true end
      b.hit[e.id] = true
      if self.isHost then self:boltHitsEnemy(b, e, b.dmg) else e.flash = 0.08 end
      self:addText(b.x, b.y - 6, tostring(math.floor(b.dmg + 0.5)), {1, 0.9, 0.6}, true)
      self:addParticles(b.x, b.y, 4, D.bolts[b.w].color, 120, 0.2)
      if b.pierce > 0 then b.pierce = b.pierce - 1 else b.dead = true; return true end
    end
  end
  local boss = self.boss
  local onBoss = false
  if boss and not b.hit.boss and boss:vulnerable() then
    for _, c in ipairs(boss:hitCircles()) do
      if U.dist(b.x, b.y, c[1], c[2]) < c[3] + b.size then onBoss = true; break end
    end
  end
  if onBoss then
    if b.explode then self:explode(b); return true end
    b.hit.boss = true
    if self.isHost then self:damageBoss(b.dmg) else boss.flash = 0.08 end
    self:addText(b.x, b.y - 6, tostring(math.floor(b.dmg + 0.5)), {1, 0.9, 0.6}, true)
    self:addParticles(b.x, b.y, 4, D.bolts[b.w].color, 120, 0.2)
    if b.pierce > 0 then b.pierce = b.pierce - 1 else b.dead = true; return true end
  end
  return false
end

-- Arrows and spells from a ranged weapon carry your relics' on-hit effects, like a blade.
function Game:boltHitsEnemy(b, e, dmg)
  local p = b.relic and self.players[b.owner]
  if p then
    self:bladeHitsEnemy(p, e, dmg)
    if not e.dead and not D.enemies[e.kind].fixed then
      E.knock(e, b.vx >= 0 and 1 or -1, D.enemies[e.kind].heavy and 60 or 140)
    end
  else
    self:damageEnemy(e, dmg, b.owner)
  end
end

function Game:explode(b)
  b.dead = true
  local r = b.explode
  if b.stun then
    self:addRing(b.x, b.y, r, {0.55, 0.85, 1}, 0.35)
    self:addRing(b.x, b.y, r * 0.6, {0.9, 1, 1}, 0.25)
    self:addParticles(b.x, b.y, 16, {0.6, 0.9, 1}, 300, 0.35)
  else
    self:addRing(b.x, b.y, r, {1, 0.55, 0.25}, 0.35)
    self:addParticles(b.x, b.y, 16, {1, 0.5, 0.2}, 260, 0.45)
  end
  self.cam.shake = math.max(self.cam.shake, 4)
  if not self.isHost then return end
  for _, e in ipairs(self.enemies) do
    if not e.dead and E.overlapsCircle(e, b.x, b.y, r) then
      self:boltHitsEnemy(b, e, b.dmg)
      if b.stun then e.stun, e.tele, e.state = math.max(e.stun, b.stun), nil, "idle" end
    end
  end
  if self.boss and self.boss:vulnerable() then
    for _, c in ipairs(self.boss:hitCircles()) do
      if U.dist(b.x, b.y, c[1], c[2]) < r + c[3] then self:damageBoss(b.dmg); break end
    end
  end
end

------------------------------------------------------------------------------ shrines / boons
function Game:checkShrines()
  local p = self.me
  if not p.alive or self.perkChoice then return end
  for _, s in ipairs(self.level.shrines) do
    if not self.usedShrines[s.id] and math.abs(p:cx() - s.x) < 34 and math.abs(p.y + p.h - s.y) < 40 then
      self.usedShrines[s.id] = true
      local opts = self:rollPerks(3)
      self.perkChoice = {options = opts, title = self:offerTitle(opts, "The old gods offer a relic")}
      self:addRing(s.x, s.y - 30, 60, {1, 0.85, 0.5}, 0.5)
      self:localEvent("heal", {amt = math.floor(p.maxHp * 0.3)})
      return
    end
  end
end

-- Offer n choices: relics you don't hold yet first, topped up with blessings once the relics run
-- out, so an offer is never empty (an empty offer would leave the game paused on a blank screen).
function Game:rollPerks(n, relicsOnly)
  local pool = {}
  for _, r in ipairs(D.relics) do
    if not self.me:hasRelic(r.id) then pool[#pool + 1] = r end
  end
  local out = {}
  for _ = 1, n do
    if #pool == 0 then break end
    out[#out + 1] = table.remove(pool, love.math.random(1, #pool))
  end
  if not relicsOnly then
    local boons = {}
    for _, b in ipairs(D.boons) do boons[#boons + 1] = b end
    while #out < n and #boons > 0 do
      out[#out + 1] = table.remove(boons, love.math.random(1, #boons))
    end
  end
  return out
end

-- the heading for a relic offer: says so when the gods have run out of relics
function Game:offerTitle(opts, default)
  for _, o in ipairs(opts) do if not o.boon then return default end end
  return "Every relic is yours. The gods offer a blessing"
end

-- grant a relic, or apply a blessing
function Game:grantPerk(perk)
  local p = self.me
  if not perk.boon then p:addRelic(perk.id); return end
  if perk.id == "vigor" then
    p.maxHp = p.maxHp + 20
    self:localEvent("heal", {amt = 999, mh = p.maxHp})
  elseif perk.id == "might" then p.stats.dmg = p.stats.dmg * 1.15
  elseif perk.id == "fortune" then self:gainCoins(math.floor(60 * self:priceMul()), p:cx(), p.y - 40)
  elseif perk.id == "haste" then p.stats.cd = p.stats.cd * 0.85
  elseif perk.id == "reach" then p.stats.reach = p.stats.reach * 1.1 end
  p.blessings = (p.blessings or 0) + 1
end

function Game:choosePerk(i)
  local pc = self.perkChoice
  if not pc or not pc.options[i] then return end
  local perk = pc.options[i]
  self.perkChoice = nil
  self:grantPerk(perk)
  self:addText(self.me:cx(), self.me.y - 24, perk.name, D.brass)
end

function Game:perkCardRect(i, n)
  local w, h, gap = 300, 190, 30
  local total = n * w + (n - 1) * gap
  return SW / 2 - total / 2 + (i - 1) * (w + gap), 250, w, h
end

------------------------------------------------------------------------------ gold & the merchant
function Game:gainCoins(n, x, y)
  n = math.floor(n or 0)
  if n <= 0 then return end
  self.me.coins = self.me.coins + n
  for _ = 1, math.min(10, 2 + math.floor(n / 4)) do
    local a = love.math.random() * math.pi * 2
    self.fxList[#self.fxList + 1] = {k = "coin", x = x or self.me:cx(), y = y or self.me:cy(), vx = math.cos(a) * 160, vy = math.sin(a) * 160 - 120,
                                     life = 0.9, max = 0.9}
  end
  self:addText(self.me:cx(), self.me.y - 30, "+" .. n .. " gold", D.gold, true)
end

function Game:priceMul() return 1 + 0.25 * (self.stage - 1) end

function Game:rollStock()
  local p, pm = self.me, self:priceMul()
  local items = {}
  local blades = {}
  for _, id in ipairs(D.weaponPool) do if id ~= p.weapon then blades[#blades + 1] = id end end
  for _ = 1, 2 do
    local id = table.remove(blades, love.math.random(1, #blades))
    local w = D.weapons[id]
    items[#items + 1] = {kind = "blade", item = id, name = w.name, desc = w.desc, price = math.floor(D.shop.blade * pm)}
  end
  local gadgets = {}
  for _, id in ipairs(D.skillPool) do if id ~= p.skill then gadgets[#gadgets + 1] = id end end
  local r = gadgets[love.math.random(1, #gadgets)]
  items[#items + 1] = {kind = "gadget", item = r, name = "Spell: " .. D.skills[r].name, desc = D.skills[r].desc, price = math.floor(D.shop.gadget * pm)}
  local v = self:rollPerks(1)[1]
  if v then
    items[#items + 1] = {kind = v.boon and "boon" or "relic", item = v.id, name = v.name, desc = v.desc,
                         price = math.floor((D.shop.relic + 20 * (self.relicsBought or 0)) * pm)}
  end
  items[#items + 1] = {kind = "ration", name = "Healing Potion", desc = "Quaff it down: restore 40 HP", price = math.floor(D.shop.ration * pm)}
  items[#items + 1] = {kind = "plate", name = "Heart Crystal", desc = "Crush it in your fist: +15 max HP and heal fully", price = math.floor(D.shop.plate * pm)}
  return items
end

function Game:checkShops()
  self.nearShop = nil
  local p = self.me
  if not p.alive then return end
  for _, s in ipairs(self.level.shops) do
    if math.abs(p:cx() - s.x) < 46 and math.abs(p.y + p.h - s.y) < 40 then
      self.nearShop = s
      self.visitedShops = self.visitedShops or {}
      local key = self.stage .. ":" .. s.id
      if not self.visitedShops[key] and not self.perkChoice then
        self.visitedShops[key] = true
        self:openShop(s)
      end
    end
  end
  if self.shop and not self.nearShop then self.shop = nil end
end

function Game:openShop(s)
  self.stocks = self.stocks or {}
  local key = self.stage .. ":" .. s.id
  if not self.stocks[key] then self.stocks[key] = self:rollStock() end
  self.shop = {key = key, items = self.stocks[key], rerolls = 0}
end

function Game:buy(i)
  local shop, p = self.shop, self.me
  local it = shop and shop.items[i]
  if not it or it.sold then return end
  if p.coins < it.price then
    self:addText(p:cx(), p.y - 30, "Not enough gold", D.crimson)
    return
  end
  p.coins = p.coins - it.price
  it.sold = true
  if it.kind == "blade" then p:equip({kind = "weapon", item = it.item})
  elseif it.kind == "gadget" then p:equip({kind = "skill", item = it.item})
  elseif it.kind == "relic" or it.kind == "boon" then
    self:grantPerk(D.relicById[it.item] or D.boonById[it.item])
    self.relicsBought = (self.relicsBought or 0) + 1
  elseif it.kind == "ration" then self:localEvent("heal", {amt = 40})
  elseif it.kind == "plate" then
    p.maxHp = p.maxHp + 15
    self:localEvent("heal", {amt = 999, mh = p.maxHp})
  end
  self:addRing(p:cx(), p:cy(), 34, D.gold, 0.35)
  self:addText(p:cx(), p.y - 30, it.name, D.gold)
end

function Game:reroll()
  local shop, p = self.shop, self.me
  if not shop then return end
  local cost = math.floor((D.shop.reroll + 5 * shop.rerolls) * self:priceMul())
  if p.coins < cost then self:addText(p:cx(), p.y - 30, "Not enough gold", D.crimson); return end
  p.coins = p.coins - cost
  shop.rerolls = shop.rerolls + 1
  local fresh = self:rollStock()
  for i, it in ipairs(shop.items) do
    if not it.sold and (it.kind == "blade" or it.kind == "gadget" or it.kind == "relic" or it.kind == "boon") and fresh[i] then shop.items[i] = fresh[i] end
  end
end

function Game:shopCardRect(i)
  local w, h, gap = 280, 120, 16
  local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
  return SW / 2 - (3 * w + 2 * gap) / 2 + col * (w + gap), 230 + row * (h + gap), w, h
end
function Game:shopButtonRect(i)
  return SW / 2 - 250 + (i - 1) * 270, 508, 230, 40
end

------------------------------------------------------------------------------ input
function Game:keypressed(key)
  local p = self.me
  if self.perkChoice then
    local n = tonumber(key)
    if n then self:choosePerk(n); return end
  end
  if self.shop then
    local n = tonumber(key)
    if n then self:buy(n)
    elseif key == "r" then self:reroll()
    elseif key == "q" or key == "escape" then self.shop = nil end
    return
  end
  if key == "f3" then self.debugBoxes = not self.debugBoxes; return end
  if key == "w" or key == "space" then p.jumpBuffer = 0.12
  elseif key == "lshift" or key == "rshift" then self.rollPressed = true
  elseif key == "e" then self.skillPressed = true
  elseif key == "q" then if self.nearShop then self:openShop(self.nearShop) end
  elseif key == "f" then self.parryPressed = true end
end

function Game:mousepressed(x, y, button)
  if self.shop then
    if button == 1 then
      for i = 1, #self.shop.items do
        local rx, ry, rw, rh = self:shopCardRect(i)
        if x >= rx and x <= rx + rw and y >= ry and y <= ry + rh then self:buy(i); return end
      end
      local bx, by, bw, bh = self:shopButtonRect(1)
      if x >= bx and x <= bx + bw and y >= by and y <= by + bh then self:reroll(); return end
      bx, by, bw, bh = self:shopButtonRect(2)
      if x >= bx and x <= bx + bw and y >= by and y <= by + bh then self.shop = nil; return end
    end
    return
  end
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
                       sh = p.shieldTime > 0, mh = p.maxHp, dr = p.stats.darkRes, rl = p.rollT > 0,
                       br = p.barrier or nil, rc = p.relicList}, false)
  end
end

function Game:snapshot()
  local ps, es, ss = {}, {}, {}
  for _, p in ipairs(self.playerList) do
    ps[#ps + 1] = {i = p.id, x = p.isLocal and p.x or p.tx, y = p.isLocal and p.y or p.ty, a = p.aim,
                   h = p.hp, mh = p.maxHp, al = p.alive, w = p:weaponId(), sh = p:hasShield() and true or false,
                   rl = p:isRolling() and true or false}
  end
  for _, e in ipairs(self.enemies) do
    es[#es + 1] = {i = e.id, k = e.kind, x = e.x, y = e.y, vx = e.vx, vy = e.vy, h = e.hp, m = e.maxHp,
                   f = e.face, s = e.state, st = e.stun > 0, tl = e.tele, el = e.elite, bn = e.burn and true or nil,
                   aa = e.aimA, fz = (e.frozen or 0) > 0 or nil}
  end
  for _, s in ipairs(self.eshots) do ss[#ss + 1] = {s.x, s.y, s.vx, s.vy, s.r, s.g or 0} end
  local snap = {t = "s", sg = self.stage, d = self.darkX, ds = self.darkSpeed, tm = self.time, sc = self.stageTime, p = ps, e = es, es = ss, ba = self.bossActive, bd = self.bossDone}
  if self.boss then snap.b = self.boss:snap() end
  return snap
end

function Game:applySnapshot(s)
  local L = self.level
  if s.sg ~= self.stage then return end -- stale packet from the previous chapter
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
        p.remoteWeapon, p.remoteShield, p.remoteRoll = D.weapons[r.w] and r.w or "spada", r.sh, r.rl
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
      e.burn, e.aimA = r.bn and {t = 1, dps = 0} or nil, tonumber(r.aa)
      e.frozen = r.fz and 0.2 or nil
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
    if self.boss and self.boss.kind == s.b.k then self.boss:applySnap(s.b) else self.boss = Bosses.fromSnap(s.b) end
  end
  if s.bd and not self.bossDone then
    L:openExit()
    self.bossActive, self.bossDone, self.boss = false, true, nil
  end
  if s.ba and not L.gateClosed and not self.bossDone then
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
      p.remoteRoll = msg.rl and true or false
      if self.time >= (p.barrierGrace or 0) then p.remoteBarrier = msg.br and true or false end
      if type(msg.rc) == "table" then
        local set = {}
        for _, id in ipairs(msg.rc) do if D.relicById[id] then set[id] = true end end
        p.remoteRelics = set
      end
      if type(msg.mh) == "number" then p.maxHp = U.clamp(math.floor(msg.mh), 1, 600) end
      if type(msg.dr) == "number" then p.stats.darkRes = U.clamp(msg.dr, 0, 0.8) end
    elseif t == "swing" then
      if D.weapons[msg.w] and type(msg.x) == "number" and type(msg.y) == "number" and type(msg.a) == "number" then
        msg.o = fromId
        msg.i = U.clamp(math.floor(tonumber(msg.i) or 1), 1, D.weapons[msg.w].combo)
        msg.dm = U.clamp(tonumber(msg.dm) or 1, 0.25, 12)
        msg.rm = U.clamp(tonumber(msg.rm) or 1, 1, 2)
        -- trust the client's position only near where we last saw them
        msg.x = U.clamp(msg.x, p:cx() - 160, p:cx() + 160)
        msg.y = U.clamp(msg.y, p:cy() - 160, p:cy() + 160)
        msg.gh, msg.sp = msg.gh and true or nil, msg.sp and true or nil
        if not msg.gh and not msg.sp then p:startSwingFx(msg.w, msg.a, msg.i) end
        self:resolveSwing(p, msg.w, msg.x, msg.y, msg.a, msg.i, msg.dm, msg.rm, msg.sp)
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
        if not msg.gh and not msg.sp then p:startSwingFx(msg.w, msg.a, msg.i or 1) end
        self:resolveSwing(p, msg.w, msg.x, msg.y, msg.a, msg.i or 1, msg.dm or 1, msg.rm or 1, msg.sp)
      end
    elseif t == "fx" then
      if type(msg.e) == "table" then self:applyFx(msg.e) end
    elseif t == "take" then
      local pk = self.level.pickupById[msg.id]
      local p = self.players[msg.who]
      if pk and not pk.taken then
        pk.taken = true
        if p then
          if msg.who == self.localId and pk.kind == "gold" then self:gainCoins(tonumber(pk.item) or 0, pk.x, pk.y)
          elseif msg.who == self.localId and pk.kind ~= "heal" then p:equip(pk)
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
    elseif f.k == "coin" then
      -- burst out, then get pulled into the purse
      local tx, ty = self.me:cx(), self.me:cy()
      local pull = (1 - f.life / f.max) * 14
      f.vx = f.vx + (tx - f.x) * pull * dt
      f.vy = f.vy + (ty - f.y) * pull * dt
      f.vx, f.vy = f.vx * (1 - dt * 2.5), f.vy * (1 - dt * 2.5)
      f.x, f.y = f.x + f.vx * dt, f.y + f.vy * dt
      if U.dist(f.x, f.y, tx, ty) < 14 and f.life < f.max - 0.25 then f.life = 0 end
    end
  end
  U.removeIf(self.fxList, function(f) return f.life <= 0 end)
  if #self.fxList > 900 then
    local trimmed = {}
    for i = #self.fxList - 700, #self.fxList do trimmed[#trimmed + 1] = self.fxList[i] end
    self.fxList = trimmed
  end
end

require("src.render")(Game)

return Game
