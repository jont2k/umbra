-- Procedural level generation. Same seed => identical level on every machine.
local U = require "src.util"
local D = require "src.data"

local Level = {}
Level.__index = Level
local T = 32
Level.TILE = T
local floor = math.floor

function Level:get(tx, ty)
  if tx < 1 or tx > self.W then return 1 end
  return self.tiles[tx][ty] or 0
end
function Level:isSolid(tx, ty) return self:get(tx, ty) == 1 end
function Level:solidAtPixel(px, py) return self:isSolid(floor(px / T) + 1, floor(py / T) + 1) end
function Level:anyAtPixel(px, py) return self:get(floor(px / T) + 1, floor(py / T) + 1) ~= 0 end

function Level:rectSolid(x, y, w, h)
  for tx = floor(x / T) + 1, floor((x + w - 0.01) / T) + 1 do
    for ty = floor(y / T) + 1, floor((y + h - 0.01) / T) + 1 do
      if self:isSolid(tx, ty) then return true end
    end
  end
  return false
end

function Level:los(x1, y1, x2, y2)
  local steps = math.max(1, math.ceil(U.dist(x1, y1, x2, y2) / 12))
  for i = 1, steps - 1 do
    local t = i / steps
    if self:solidAtPixel(x1 + (x2 - x1) * t, y1 + (y2 - y1) * t) then return false end
  end
  return true
end

function Level:raycast(x, y, ang, maxd)
  local dx, dy = math.cos(ang), math.sin(ang)
  local d = 0
  while d < maxd do
    d = d + 8
    if self:solidAtPixel(x + dx * d, y + dy * d) then return x + dx * d, y + dy * d, true end
  end
  return x + dx * maxd, y + dy * maxd, false
end

-- Y of the first surface (solid or platform) at/below py, or nil over a pit.
function Level:groundBelow(px, py)
  local tx = floor(px / T) + 1
  for ty = math.max(1, floor(py / T) + 1), self.H do
    if self:get(tx, ty) ~= 0 then return (ty - 1) * T end
  end
  return nil
end

function Level:setGate(closed)
  for ty = 1, self.arenaFloor - 1 do self.tiles[self.gateCol][ty] = closed and 1 or 0 end
  self.gateClosed = closed
end

function Level.generate(seed)
  local rng = love.math.newRandomGenerator(seed)
  local L = setmetatable({tiles = {}, H = 22, TILE = T, spawns = {}, pickups = {}, pickupById = {}, shrines = {}, decor = {}}, Level)
  local H = L.H
  local function col(x) local c = L.tiles[x]; if not c then c = {}; L.tiles[x] = c end; return c end
  local function set(x, y, v) col(x)[y] = v end
  local function ground(x, top) local c = col(x); for y = top, H do c[y] = 1 end end
  local function cx(c) return (c - 0.5) * T end

  local pid = 0
  local function addPickup(kind, item, tx, row)
    pid = pid + 1
    local pk = {id = pid, kind = kind, item = item, x = cx(tx), y = (row - 1) * T - 18, taken = false}
    L.pickups[#L.pickups + 1] = pk
    L.pickupById[pid] = pk
  end
  local function addSpawn(kind, tx, row)
    L.spawns[#L.spawns + 1] = {kind = kind, x = cx(tx), y = (row - 1) * T, done = false}
  end
  local function randomEnemy(progress)
    local pool = {"crawler", "crawler"}
    if progress > 0.10 then pool[#pool + 1] = "spitter" end
    if progress > 0.25 then pool[#pool + 1] = "shade" end
    if progress > 0.45 then pool[#pool + 1] = "brute"; pool[#pool + 1] = "spitter" end
    return pool[rng:random(1, #pool)]
  end
  local function maybeLoot(x1, x2, row, chance)
    if x2 < x1 or rng:random() >= (chance or 0.24) then return end
    local tx = rng:random(x1, x2)
    if rng:random() < 0.68 then addPickup("weapon", D.weaponPool[rng:random(1, #D.weaponPool)], tx, row)
    else addPickup("skill", D.skillPool[rng:random(1, #D.skillPool)], tx, row) end
  end

  -- Starting area
  local x, gh = 1, 18
  for _ = 1, 24 do ground(x, gh); x = x + 1 end
  L.spawnX, L.spawnY = 5 * T, (gh - 1) * T
  addPickup("weapon", D.weaponPool[rng:random(1, #D.weaponPool)], 17, gh)

  local length = 250 + rng:random(0, 40)
  local nextShrine = 85
  while x < length do
    local progress = x / length
    local ec = 0.55 + progress * 0.4  -- enemy chance
    if x >= nextShrine then
      local x1 = x
      for _ = 1, 12 do ground(x, gh); x = x + 1 end
      L.shrines[#L.shrines + 1] = {id = #L.shrines + 1, x = cx(x1 + 6), y = (gh - 1) * T}
      nextShrine = nextShrine + 85
    else
      local r = rng:random()
      if r < 0.20 then -- gap jump
        local w = rng:random(2, 4)
        local dh = rng:random(-2, 2)
        if w == 4 then dh = math.max(dh, 0) elseif w == 3 then dh = math.max(dh, -1) end
        x = x + w
        gh = U.clamp(gh + dh, 13, 19)
        local len, x1 = rng:random(5, 9), x
        for _ = 1, len do ground(x, gh); x = x + 1 end
        if rng:random() < ec then addSpawn(randomEnemy(progress), x1 + rng:random(2, len - 1), gh) end
        maybeLoot(x1 + 1, x - 2, gh)
      elseif r < 0.38 then -- step up/down
        local dh = rng:random(1, 3) * (rng:random() < 0.5 and -1 or 1)
        gh = U.clamp(gh + dh, 12, 19)
        local len, x1 = rng:random(6, 11), x
        for _ = 1, len do ground(x, gh); x = x + 1 end
        if rng:random() < 0.5 then
          local px = x1 + rng:random(1, 3)
          for i = 0, rng:random(3, 5) - 1 do set(px + i, gh - 4, 2) end
        end
        if rng:random() < ec then addSpawn(randomEnemy(progress), x1 + rng:random(2, len - 1), gh) end
        maybeLoot(x1 + 1, x - 2, gh)
      elseif r < 0.54 then -- platform bridge over a pit
        local pitW, x1 = rng:random(7, 11), x
        local c, ph = x + 1, gh - rng:random(2, 3)
        while c < x1 + pitW - 1 do
          local pl = rng:random(3, 4)
          for i = 0, pl - 1 do if c + i < x1 + pitW then set(c + i, ph, 2) end end
          c = c + pl + rng:random(1, 2)
          ph = U.clamp(ph + rng:random(-1, 1), gh - 4, gh - 1)
        end
        if progress > 0.25 and rng:random() < 0.4 then addSpawn("shade", x1 + floor(pitW / 2), gh - 5) end
        x = x1 + pitW
        local len = rng:random(4, 7)
        for _ = 1, len do ground(x, gh); x = x + 1 end
      elseif r < 0.70 then -- cover blocks
        local len, x1 = rng:random(10, 14), x
        for _ = 1, len do ground(x, gh); x = x + 1 end
        local bx, bh = x1 + rng:random(3, len - 5), rng:random(1, 2)
        for i = 0, 1 do for y = gh - bh, gh - 1 do set(bx + i, y, 1) end end
        if rng:random() < ec then addSpawn(randomEnemy(progress), bx + 3, gh) end
        if progress > 0.3 and rng:random() < ec * 0.6 then addSpawn(randomEnemy(progress), x1 + 1, gh) end
        maybeLoot(x1 + 1, bx - 1, gh)
      elseif r < 0.84 then -- floating ledge with a stair platform
        local len, x1 = rng:random(12, 16), x
        for _ = 1, len do ground(x, gh); x = x + 1 end
        local lh, lx, lw = gh - rng:random(4, 5), x1 + rng:random(4, 6), rng:random(4, 6)
        for i = 0, lw - 1 do set(lx + i, lh, 1); set(lx + i, lh + 1, 1) end
        set(lx - 3, gh - 2, 2); set(lx - 2, gh - 2, 2)
        if rng:random() < ec then addSpawn(rng:random() < 0.6 and "spitter" or randomEnemy(progress), lx + floor(lw / 2), lh) end
        if rng:random() < ec * 0.5 then addSpawn(randomEnemy(progress), lx + lw + 1, gh) end
        maybeLoot(lx, lx + lw - 1, lh, 0.3)
      else -- flat with a floating platform
        local len, x1 = rng:random(8, 12), x
        for _ = 1, len do ground(x, gh); x = x + 1 end
        local pr, px, pl = gh - rng:random(3, 4), x1 + rng:random(1, 3), rng:random(3, 5)
        for i = 0, pl - 1 do set(px + i, pr, 2) end
        if rng:random() < ec then addSpawn(randomEnemy(progress), x1 + len - 2, gh) end
        if progress > 0.5 and rng:random() < 0.5 then addSpawn(randomEnemy(progress), x1 + 2, gh) end
        maybeLoot(px, px + pl - 1, pr)
      end
    end
  end

  -- Approach + final shrine before the boss
  local approachStart = x
  for _ = 1, 8 do ground(x, gh); x = x + 1 end
  L.shrines[#L.shrines + 1] = {id = #L.shrines + 1, x = cx(approachStart + 3), y = (gh - 1) * T}

  -- Boss arena
  local arenaFloor, AW = 19, 40
  L.arenaFloor = arenaFloor
  L.gateCol = x
  ground(x, arenaFloor); x = x + 1
  local arenaStart = x
  for _ = 1, AW do ground(x, arenaFloor); x = x + 1 end
  for _ = 1, 2 do for y = 1, H do set(x, y, 1) end; x = x + 1 end
  local function plat(c1, c2, row) for c = c1, c2 do set(c, row, 2) end end
  plat(arenaStart + 5, arenaStart + 10, 15)
  plat(arenaStart + 29, arenaStart + 34, 15)
  plat(arenaStart + 17, arenaStart + 22, 12)

  L.W = x - 1
  for c = 1, L.W do col(c) end
  L.arenaX = (arenaStart - 1) * T
  L.arenaEndX = (arenaStart - 1 + AW) * T
  L.arenaY = (arenaFloor - 1) * T
  L.bossX = L.arenaX + AW * T / 2
  L.bossY = 6 * T
  L.gateClosed = false

  -- Background skyline (two parallax layers): domes, campanili, tiled roofs, cypresses
  local kinds = {"roof", "roof", "tower", "dome", "cypress", "cypress", "campanile"}
  local bx, far = -100, L.W * T * 0.5 + 1500
  while bx < far do
    local p = rng:random() < 0.5 and 0.15 or 0.4
    local kind = kinds[rng:random(1, #kinds)]
    local w, h = rng:random(40, 100), rng:random(70, p < 0.3 and 260 or 200)
    if kind == "dome" then w, h = rng:random(90, 150), rng:random(140, 230)
    elseif kind == "cypress" then w, h = rng:random(14, 22), rng:random(60, 130)
    elseif kind == "campanile" or kind == "tower" then w, h = rng:random(24, 40), rng:random(170, 300) end
    L.decor[#L.decor + 1] = {x = bx, w = w, h = h, p = p, kind = kind, lit = rng:random() < 0.4}
    bx = bx + rng:random(30, 110)
  end
  table.sort(L.decor, function(a, b) return a.p < b.p end)
  return L
end

return Level
