-- Procedural level generation. Same seed + stage => identical level on every machine.
-- Tiles: 0 empty, 1 solid, 2 one-way platform, 3 spikes (solid, hurts), 4 column/post (solid, drawn differently)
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
local SOLID = {[1] = true, [3] = true, [4] = true}
function Level:isSolid(tx, ty) return SOLID[self:get(tx, ty)] == true end
function Level:solidAtPixel(px, py) return self:isSolid(floor(px / T) + 1, floor(py / T) + 1) end
function Level:anyAtPixel(px, py) return self:get(floor(px / T) + 1, floor(py / T) + 1) ~= 0 end
function Level:tileAtPixel(px, py) return self:get(floor(px / T) + 1, floor(py / T) + 1) end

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

function Level:groundBelow(px, py)
  local tx = floor(px / T) + 1
  for ty = math.max(1, floor(py / T) + 1), self.H do
    if self:get(tx, ty) ~= 0 then return (ty - 1) * T end
  end
  return nil
end

function Level:setGate(closed)
  if not self.gateCol then return end
  for ty = 1, self.arenaFloor - 1 do self.tiles[self.gateCol][ty] = closed and 1 or 0 end
  self.gateClosed = closed
end

-- Moving platforms follow a sine path driven by the level clock, so every machine agrees.
function Level:moverPos(m, t)
  local k = math.sin((t or self.clock) * 2 * math.pi / m.period + m.phase)
  return m.x + m.dx * k, m.y + m.dy * k
end

local function weightedPick(rng, weights)
  local total = 0
  for _, w in pairs(weights) do total = total + w end
  local keys = {}
  for k in pairs(weights) do keys[#keys + 1] = k end
  table.sort(keys) -- deterministic order
  local r = rng:random() * total
  for _, k in ipairs(keys) do
    r = r - weights[k]
    if r <= 0 then return k end
  end
  return keys[#keys]
end

function Level.generate(seed, stage)
  stage = stage or 1
  local st = D.stages[stage]
  local rng = love.math.newRandomGenerator(seed)
  local L = setmetatable({tiles = {}, H = 22, TILE = T, spawns = {}, pickups = {}, pickupById = {}, shrines = {},
                          decor = {}, movers = {}, torches = {}, stage = stage, biome = st.id, st = st, clock = 0}, Level)
  local H = L.H
  local function col(x) local c = L.tiles[x]; if not c then c = {}; L.tiles[x] = c end; return c end
  local function set(x, y, v) col(x)[y] = v end
  local function ground(x, top) local c = col(x); for y = top, H do c[y] = 1 end end
  local function cx(c) return (c - 0.5) * T end
  local diff = (stage - 1) / (#D.stages - 1)

  local pid = 0
  local function addPickup(kind, item, tx, row)
    pid = pid + 1
    local pk = {id = pid, kind = kind, item = item, x = cx(tx), y = (row - 1) * T - 18, taken = false}
    L.pickups[#L.pickups + 1] = pk
    L.pickupById[pid] = pk
  end
  local function foe() return weightedPick(rng, st.foes) end
  local function addSpawn(kind, tx, row)
    local elite = rng:random() < st.elite
    L.spawns[#L.spawns + 1] = {kind = kind or foe(), x = cx(tx), y = (row - 1) * T, done = false, elite = elite}
  end
  local function maybeLoot(x1, x2, row, chance)
    if x2 < x1 or rng:random() >= (chance or 0.2) then return end
    local tx = rng:random(x1, x2)
    if rng:random() < 0.6 then addPickup("weapon", D.weaponPool[rng:random(1, #D.weaponPool)], tx, row)
    else addPickup("skill", D.skillPool[rng:random(1, #D.skillPool)], tx, row) end
  end
  local function addMover(x, y, w, dx, dy, period, kind)
    L.movers[#L.movers + 1] = {x = x, y = y, w = w, dx = dx, dy = dy, period = period, phase = rng:random() * 6.28, kind = kind}
  end

  local x, gh = 1, 18
  local ec = 0.55
  local S = {} -- segment builders; each advances x (and may change gh)

  function S.gap()
    local w = rng:random(2, 4)
    local dh = rng:random(-2, 2)
    if w == 4 then dh = math.max(dh, 0) elseif w == 3 then dh = math.max(dh, -1) end
    x = x + w
    gh = U.clamp(gh + dh, 13, 19)
    local len, x1 = rng:random(5, 9), x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, x1 + rng:random(2, len - 1), gh) end
    maybeLoot(x1 + 1, x - 2, gh)
  end
  function S.step()
    local dh = rng:random(1, 3) * (rng:random() < 0.5 and -1 or 1)
    gh = U.clamp(gh + dh, 12, 19)
    local len, x1 = rng:random(6, 11), x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    if rng:random() < 0.5 then
      local px = x1 + rng:random(1, 3)
      for i = 0, rng:random(3, 5) - 1 do set(px + i, gh - 4, 2) end
    end
    if rng:random() < ec then addSpawn(nil, x1 + rng:random(2, len - 1), gh) end
    maybeLoot(x1 + 1, x - 2, gh)
  end
  function S.bridge()
    local pitW, x1 = rng:random(7, 11), x
    local c, ph = x + 1, gh - rng:random(2, 3)
    while c < x1 + pitW - 1 do
      local pl = rng:random(3, 4)
      for i = 0, pl - 1 do if c + i < x1 + pitW then set(c + i, ph, 2) end end
      c = c + pl + rng:random(1, 2)
      ph = U.clamp(ph + rng:random(-1, 1), gh - 4, gh - 1)
    end
    if st.foes.shade and rng:random() < 0.4 then addSpawn("shade", x1 + floor(pitW / 2), gh - 5) end
    x = x1 + pitW
    for _ = 1, rng:random(4, 7) do ground(x, gh); x = x + 1 end
  end
  function S.cover()
    local len, x1 = rng:random(10, 14), x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    local bx, bh = x1 + rng:random(3, len - 5), rng:random(1, 2)
    for i = 0, 1 do for y = gh - bh, gh - 1 do set(bx + i, y, 1) end end
    if rng:random() < ec then addSpawn(nil, bx + 3, gh) end
    if rng:random() < ec * 0.5 then addSpawn(nil, x1 + 1, gh) end
    maybeLoot(x1 + 1, bx - 1, gh)
  end
  function S.ledge()
    local len, x1 = rng:random(12, 16), x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    local lh, lx, lw = gh - rng:random(4, 5), x1 + rng:random(4, 6), rng:random(4, 6)
    for i = 0, lw - 1 do set(lx + i, lh, 1); set(lx + i, lh + 1, 1) end
    set(lx - 3, gh - 2, 2); set(lx - 2, gh - 2, 2)
    if rng:random() < ec then addSpawn(rng:random() < 0.6 and "spitter" or nil, lx + floor(lw / 2), lh) end
    if rng:random() < ec * 0.5 then addSpawn(nil, lx + lw + 1, gh) end
    maybeLoot(lx, lx + lw - 1, lh, 0.3)
  end
  function S.float()
    local len, x1 = rng:random(8, 12), x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    local pr, px, pl = gh - rng:random(3, 4), x1 + rng:random(1, 3), rng:random(3, 5)
    for i = 0, pl - 1 do set(px + i, pr, 2) end
    if rng:random() < ec then addSpawn(nil, x1 + len - 2, gh) end
    if rng:random() < ec * 0.4 then addSpawn(nil, x1 + 2, gh) end
    maybeLoot(px, px + pl - 1, pr)
  end
  -- Catacombs: a low crypt tunnel (ceiling 4 tiles up)
  function S.corridor()
    local len, x1 = rng:random(12, 18), x
    gh = U.clamp(gh, 14, 19)
    for _ = 1, len do
      ground(x, gh)
      for y = 1, gh - 5 do set(x, y, 1) end
      x = x + 1
    end
    if rng:random() < 0.6 then
      local sx = x1 + rng:random(4, len - 6)
      for i = 0, 1 do set(sx + i, gh, 3) end
    end
    addSpawn("crawler", x1 + floor(len / 2), gh)
    if rng:random() < ec * 0.5 then addSpawn(nil, x1 + len - 2, gh) end
    maybeLoot(x1 + 1, x1 + 3, gh, 0.25)
  end
  -- Spikes across the floor, a beam above to cross them
  function S.spikepit()
    local pre, sp, post = rng:random(3, 4), rng:random(4, 6), rng:random(3, 5)
    local x1 = x
    for _ = 1, pre do ground(x, gh); x = x + 1 end
    local sx = x
    for _ = 1, sp do ground(x, gh); set(x, gh, 3); x = x + 1 end
    for _ = 1, post do ground(x, gh); x = x + 1 end
    for c = sx - 1, sx + sp do set(c, gh - 3, 2) end
    if rng:random() < ec then addSpawn(nil, x - 2, gh) end
    maybeLoot(sx, sx + sp - 1, gh - 3, 0.25)
  end
  -- Cathedral site: scaffold stairs up to a high timber walkway, with a floor below
  function S.climb()
    local len, x1 = rng:random(18, 22), x
    gh = U.clamp(gh, 16, 19)
    for _ = 1, len do ground(x, gh); x = x + 1 end
    local rows = {gh - 3, gh - 6, gh - 9}
    for i, r in ipairs(rows) do
      local px = x1 + (i - 1) * 4 + 1
      for k = 0, 2 do set(px + k, math.max(5, r), 2) end
    end
    local wy = math.max(5, gh - 9)
    local wx = x1 + 13
    local c = wx
    while c < x1 + len - 1 do
      local seg = rng:random(2, 4)
      for k = 0, seg - 1 do if c + k < x1 + len then set(c + k, wy, 1) end end
      c = c + seg + 2
    end
    if rng:random() < ec then addSpawn("spitter", wx + 1, wy) end
    if rng:random() < ec then addSpawn(nil, x1 + floor(len / 2), gh) end
    maybeLoot(wx, wx + 2, wy, 0.45)
  end
  -- Cathedral site: rope lift up a cliff
  function S.lift()
    local ng = U.clamp(gh - rng:random(4, 5), 9, 19)
    if ng == gh then S.step(); return end
    local pitW = 6 -- leaves a 2-tile hop from the lift to the far ledge
    local x1 = x
    local lowTop, highTop = (gh - 1) * T, (ng - 1) * T
    -- column x1 is the first empty one; the lift sits one tile in from the near edge
    addMover(x1 * T, (lowTop + highTop) / 2 - 6, 3 * T, 0, (lowTop - highTop) / 2 + 6, 4.5, "lift")
    x = x1 + pitW
    gh = ng
    local len = rng:random(5, 8)
    local x2 = x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, x2 + len - 2, gh) end
  end
  -- Lagoon: a gondola ferries you across a canal
  function S.gondola()
    local pitW, x1 = rng:random(9, 12), x
    local w = 3 * T
    local left, right = (x1 - 1) * T + 6, (x1 + pitW - 1) * T - w - 6
    addMover((left + right) / 2, (gh - 1) * T + 6, w, (right - left) / 2, 0, 3.2 + rng:random() * 1.4, "gondola")
    x = x1 + pitW
    local len = rng:random(5, 8)
    local x2 = x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, x2 + len - 2, gh) end
    if st.foes.shade and rng:random() < 0.35 then addSpawn("shade", x1 + floor(pitW / 2), gh - 5) end
  end
  -- Lagoon: hop across striped mooring posts
  function S.pali()
    local x1 = x
    local posts = rng:random(3, 4)
    x = x + 2
    for _ = 1, posts do
      local top = U.clamp(gh - rng:random(0, 1), 12, 19)
      for y = top, H do set(x, y, 4) end
      x = x + 3
    end
    local len = rng:random(5, 8)
    local x2 = x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, x2 + 2, gh) end
    if rng:random() < 0.3 then addPickup("heal", "heal", x1 + 5, gh - 1) end
  end
  -- Palace: marble columns to vault over, with foes between them
  function S.colonnade()
    local len, x1 = rng:random(16, 20), x
    gh = U.clamp(gh, 14, 19)
    for _ = 1, len do ground(x, gh); x = x + 1 end
    local c = x1 + 3
    local first = true
    while c < x1 + len - 3 do
      local hgt = rng:random(2, 3)
      for k = 0, 1 do for y = gh - hgt, gh - 1 do set(c + k, y, 4) end end
      if not first and rng:random() < ec then addSpawn(nil, c - 2, gh) end
      first = false
      c = c + rng:random(5, 6)
    end
    maybeLoot(x1 + 1, x1 + 2, gh, 0.25)
  end
  -- Palace: spiked floor with a gilded platform gliding above
  function S.hall()
    local pre, sp = 3, rng:random(7, 9)
    for _ = 1, pre do ground(x, gh); x = x + 1 end
    local sx = x
    for _ = 1, sp do ground(x, gh); set(x, gh, 3); x = x + 1 end
    local w = 3 * T
    local left, right = (sx - 2) * T, (sx + sp) * T - w
    addMover((left + right) / 2, (gh - 3) * T, w, (right - left) / 2, 0, 3.6, "chandelier")
    local x2 = x
    for _ = 1, rng:random(4, 6) do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, x2 + 2, gh) end
  end

  -- Starting area
  for _ = 1, 22 do ground(x, gh); x = x + 1 end
  L.spawnX, L.spawnY = 5 * T, (gh - 1) * T
  if stage == 1 then addPickup("weapon", D.weaponPool[rng:random(1, #D.weaponPool)], 17, gh) end

  local length = st.len + rng:random(0, 25)
  local midShrine = floor(length * 0.5)
  local shrineDone = false
  while x < length do
    local progress = x / length
    ec = 0.5 + diff * 0.2 + progress * 0.25
    if not shrineDone and x >= midShrine then
      local x1 = x
      for _ = 1, 12 do ground(x, gh); x = x + 1 end
      L.shrines[#L.shrines + 1] = {id = #L.shrines + 1, x = cx(x1 + 6), y = (gh - 1) * T}
      shrineDone = true
    else
      S[weightedPick(rng, st.segs)]()
    end
  end

  -- Approach + altar
  local approachStart = x
  for _ = 1, 8 do ground(x, gh); x = x + 1 end
  L.shrines[#L.shrines + 1] = {id = #L.shrines + 1, x = cx(approachStart + 3), y = (gh - 1) * T}

  if st.final then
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
    L.arenaX = (arenaStart - 1) * T
    L.arenaEndX = (arenaStart - 1 + AW) * T
    L.arenaY = (arenaFloor - 1) * T
    L.bossX = L.arenaX + AW * T / 2
    L.bossY = 6 * T
    L.endX, L.mapEnd = L.arenaX, L.arenaEndX
  else
    -- The Porta: walk through it to reach the next Canto
    local x1 = x
    for _ = 1, 10 do ground(x, gh); x = x + 1 end
    L.exitX = cx(x1 + 6)
    L.exitY = (gh - 1) * T
    for _ = 1, 30 do ground(x, gh); x = x + 1 end
    L.endX, L.mapEnd = L.exitX, L.exitX
  end
  L.gateClosed = false

  L.W = x - 1
  for c = 1, L.W do col(c) end

  -- Catacomb ceiling: an uneven vault that always leaves at least 7 tiles of headroom
  if st.ceiling then
    for c = 1, L.W do
      local top
      for y = 1, H do if SOLID[L.tiles[c][y]] or L.tiles[c][y] == 2 then top = y; break end end
      local depth = 2 + floor((math.sin(c * 0.21) + 1) * 0.8 + (math.sin(c * 0.07 + 1) + 1) * 0.5)
      if top then depth = math.min(depth, top - 8) end
      for y = 1, depth do
        if (L.tiles[c][y] or 0) == 0 then L.tiles[c][y] = 1 end
      end
    end
    for c = 8, L.W - 4, 11 do L.torches[#L.torches + 1] = {x = cx(c), y = 7 * T + (c % 3) * 20} end
  end
  if st.id == "palazzo" then
    for c = 10, L.W - 4, 14 do L.torches[#L.torches + 1] = {x = cx(c), y = 5 * T} end
  end

  -- Background skyline (outdoor Cantos)
  if not st.interior then
    local kinds = st.id == "cantiere" and {"roof", "tower", "crane", "dome", "cypress", "campanile"}
               or st.id == "laguna" and {"palazzo", "palazzo", "campanile", "dome", "roof"}
               or {"roof", "roof", "tower", "dome", "cypress", "cypress", "campanile"}
    local bx, far = -100, L.W * T * 0.5 + 1500
    while bx < far do
      local p = rng:random() < 0.5 and 0.15 or 0.4
      local kind = kinds[rng:random(1, #kinds)]
      local w, h = rng:random(40, 100), rng:random(70, p < 0.3 and 260 or 200)
      if kind == "dome" then w, h = rng:random(90, 150), rng:random(140, 230)
      elseif kind == "cypress" then w, h = rng:random(14, 22), rng:random(60, 130)
      elseif kind == "campanile" or kind == "tower" then w, h = rng:random(24, 40), rng:random(170, 300)
      elseif kind == "crane" then w, h = rng:random(80, 120), rng:random(220, 320)
      elseif kind == "palazzo" then w, h = rng:random(90, 160), rng:random(110, 190) end
      L.decor[#L.decor + 1] = {x = bx, w = w, h = h, p = p, kind = kind, lit = rng:random() < 0.4}
      bx = bx + rng:random(30, 110)
    end
    table.sort(L.decor, function(a, b) return a.p < b.p end)
  end
  return L
end

return Level
