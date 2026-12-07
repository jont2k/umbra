-- Procedural level generation. Same seed + stage => identical level on every machine.
-- Tiles: 0 empty, 1 solid, 2 one-way platform, 3 spikes (solid, hurts), 4 column/post, 5 ship timber (all solid but 2)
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
local SOLID = {[1] = true, [3] = true, [4] = true, [5] = true}
Level.SOLID = SOLID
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

-- Opens the doorway in the arena's right wall once its boss falls.
function Level:openExit()
  if not self.exitDoorCol then return end
  for c = self.exitDoorCol, self.exitDoorCol + 1 do
    for ty = self.arenaFloor - 4, self.arenaFloor - 1 do self.tiles[c][ty] = 0 end
  end
  self.exitOpen = true
end

-- The chapter's own settings merged with the variant it rolled.
function Level.variantFor(seed, stage)
  local canto = D.stages[stage]
  local vr = love.math.newRandomGenerator(seed + 31)
  local v = canto.variants[vr:random(1, #canto.variants)]
  local st = {}
  for k, val in pairs(canto) do if k ~= "variants" then st[k] = val end end
  for k, val in pairs(v) do st[k] = val end
  return st
end

function Level.generate(seed, stage)
  stage = stage or 1
  local st = Level.variantFor(seed, stage)
  local rng = love.math.newRandomGenerator(seed)
  local L = setmetatable({tiles = {}, H = 22, TILE = T, spawns = {}, pickups = {}, pickupById = {}, shrines = {},
                          decor = {}, movers = {}, torches = {}, shops = {}, ships = {}, sandbags = {}, stage = stage, biome = st.id, st = st, clock = 0}, Level)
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
  local progress = 0
  local function rawSpawn(kind, tx, row)
    local elite = rng:random() < st.elite
    local d = D.enemies[kind]
    if d.flyer then
      -- rise into the air, but never into a ceiling; a gunship that won't fit becomes a drone
      local want, r = kind == "gunship" and 6 or 4, row
      for _ = 1, want do
        local c = L.tiles[tx]
        if c and SOLID[c[r - 1]] then break end
        r = r - 1
      end
      if kind == "gunship" and row - r < 5 then kind = "shade" end
      row = r
    end
    L.spawns[#L.spawns + 1] = {kind = kind, x = cx(tx), y = (row - 1) * T, done = false, elite = elite}
  end
  -- an encounter: one foe, and in later chapters often a second one alongside it
  local function addSpawn(kind, tx, row)
    kind = kind or foe()
    rawSpawn(kind, tx, row)
    if rng:random() < (st.pack or 0) + progress * 0.15 then
      local k2 = foe()
      if D.enemies[k2].fixed and D.enemies[kind].fixed then k2 = "crawler" end
      rawSpawn(k2, tx + (rng:random() < 0.5 and -2 or 2), row)
    end
  end
  local function gold(tx, row)
    addPickup("gold", math.floor((6 + rng:random(0, 8)) * (1 + 0.25 * (stage - 1))), tx, row)
  end
  local function maybeLoot(x1, x2, row, chance)
    if x2 < x1 then return end
    if rng:random() < 0.22 * (st.gold or 1) then gold(rng:random(x1, x2), row) end
    if rng:random() >= (chance or 0.17) then return end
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
    if st.foes.shade and rng:random() < 0.4 then
      rawSpawn((st.foes.gunship and rng:random() < 0.3) and "gunship" or "shade", x1 + floor(pitW / 2), gh - 1)
    end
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
    if rng:random() < ec then
      local k = rng:random() < 0.6 and "spitter" or nil
      if st.foes.turret and rng:random() < 0.35 then k = "turret" end
      addSpawn(k, lx + floor(lw / 2), lh)
    end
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
    if st.foes.shade and rng:random() < 0.35 then
      rawSpawn((st.foes.gunship and rng:random() < 0.3) and "gunship" or "shade", x1 + floor(pitW / 2), gh - 1)
    end
  end
  -- Marsh / grotto: hop across wooden stilts over the water. Never a 1-tile perch: every post is at
  -- least 2 wide and gaps are at most 2 tiles. Three layouts:
  --   "wide"   - broad posts (2-3 wide) at slightly varying heights
  --   "planks" - 2-wide posts joined here and there by a plank bridge you can run straight across
  --   "stairs" - 3-wide posts that step up and back down again
  function S.pali()
    local x1 = x
    local variant = ({"wide", "planks", "stairs"})[rng:random(1, 3)]
    local function post(px, w, top)
      top = U.clamp(top, 12, 19)
      for i = 0, w - 1 do for y = top, H do set(px + i, y, 4) end end
      return top
    end
    x = x + 2
    if variant == "wide" then
      for _ = 1, rng:random(3, 4) do
        local w = rng:random(2, 3)
        post(x, w, gh - rng:random(0, 1))
        x = x + w + 2
      end
    elseif variant == "planks" then
      local n = rng:random(3, 4)
      local prevTop
      for i = 1, n do
        local top = post(x, 2, gh - rng:random(0, 1))
        if prevTop and rng:random() < 0.6 then
          -- a plank across the gap, at the higher of the two tops
          local py = math.min(top, prevTop)
          for c = x - 2, x - 1 do set(c, py, 2) end
        end
        prevTop = top
        x = x + 4
      end
    else
      local tops = {0, 1, 2, 1}
      for i = 1, #tops do
        post(x, 3, gh - tops[i])
        x = x + 5
      end
    end
    local len = rng:random(5, 8)
    local x2 = x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, x2 + 2, gh) end
    if rng:random() < 0.3 then addPickup("heal", "heal", x2 + 1, gh - 1) end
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

  -- Ruins / basilica: an arcade you can walk under or run along the top of
  function S.arches()
    local bays = rng:random(3, 4)
    local x1 = x
    gh = U.clamp(gh, 15, 19)
    local deck = gh - 3 -- low enough that you can always climb back out of a collapsed bay
    for _ = 1, 2 do ground(x, gh); x = x + 1 end
    for b = 1, bays do
      for _ = 1, 2 do
        ground(x, gh)
        for y = deck, gh - 1 do set(x, y, 4) end
        x = x + 1
      end
      for _ = 1, 3 do
        ground(x, gh)
        if not (b == 2 and rng:random() < 0.6) then set(x, deck, 1) end -- some spans have collapsed
        x = x + 1
      end
    end
    for _ = 1, 2 do ground(x, gh); for y = deck, gh - 1 do set(x, y, 4) end; x = x + 1 end
    for _ = 1, 3 do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn("spitter", x1 + 7, deck) end
    if rng:random() < ec then addSpawn(nil, x1 + 5, gh) end
    maybeLoot(x1 + 4, x1 + 9, deck, 0.3)
    if rng:random() < 0.5 then gold(x1 + 4, gh) end
  end
  -- Harbour: a moored ship; board up the gangplank, cross the deck, climb the rigging
  function S.ship()
    local x1 = x
    for _ = 1, 3 do ground(x, gh); x = x + 1 end
    x = x + 1 -- water between quay and hull
    local hullW = rng:random(10, 13)
    local deck = gh - 2
    local hx = x
    for i = 0, hullW - 1 do
      local top = deck
      if i == 0 or i == hullW - 1 then top = deck - 1 end -- raised bow and stern
      for y = top, H do set(x, y, 5) end
      x = x + 1
    end
    set(hx - 1, deck + 1, 2)
    set(hx + 3, deck - 3, 2); set(hx + 4, deck - 3, 2); set(hx + 5, deck - 3, 2) -- crow's nest
    L.ships[#L.ships + 1] = {x1 = (hx - 1) * T, x2 = (hx - 1 + hullW) * T, deck = (deck - 1) * T, mast = (hx + 3.5) * T}
    x = x + 2
    for _ = 1, rng:random(4, 6) do ground(x, gh); x = x + 1 end
    if rng:random() < ec then addSpawn(nil, hx + hullW - 3, deck) end
    if rng:random() < ec * 0.6 then addSpawn("bomber", hx + 4, deck - 3) end
    gold(hx + 4, deck - 3)
    maybeLoot(hx + 2, hx + hullW - 3, deck)
  end

  -- Bunker: a sandbag wall with an emplaced gun (or mortar) behind it, and a catwalk over the top
  function S.bunker()
    local len, x1 = rng:random(14, 18), x
    for _ = 1, len do ground(x, gh); x = x + 1 end
    local wx = x1 + rng:random(4, 6)
    set(wx, gh - 1, 1); set(wx + 1, gh - 1, 1)
    for c = wx - 2, wx + 4 do set(c, gh - 4, 2) end
    L.sandbags[#L.sandbags + 1] = {x = (wx - 1) * T, y = (gh - 2) * T, w = 2 * T}
    local gun = (st.foes.mortar and rng:random() < 0.4) and "mortar" or (st.foes.turret and "turret" or nil)
    if gun then rawSpawn(gun, wx + 4, gh) else addSpawn(nil, wx + 4, gh) end
    if rng:random() < ec then addSpawn(nil, x1 + len - 2, gh) end
    maybeLoot(x1 + 1, wx - 1, gh, 0.25)
  end

  -- Starting area
  for _ = 1, 22 do ground(x, gh); x = x + 1 end
  L.spawnX, L.spawnY = 5 * T, (gh - 1) * T
  if stage == 1 then addPickup("weapon", D.weaponPool[rng:random(1, #D.weaponPool)], 17, gh) end

  local length = st.len + rng:random(0, 25)
  local midShrine = floor(length * 0.5)
  local shrineDone = false
  while x < length do
    progress = x / length
    ec = 0.5 + diff * 0.4 + progress * 0.2
    if not shrineDone and x >= midShrine then
      local x1 = x
      for _ = 1, 14 do ground(x, gh); x = x + 1 end
      L.shrines[#L.shrines + 1] = {id = #L.shrines + 1, x = cx(x1 + 4), y = (gh - 1) * T}
      L.shops[#L.shops + 1] = {id = #L.shops + 1, x = cx(x1 + 10), y = (gh - 1) * T}
      shrineDone = true
    else
      S[weightedPick(rng, st.segs)]()
    end
  end

  -- Approach: a shrine and the merchant before the boss
  local approachStart = x
  for _ = 1, 14 do ground(x, gh); x = x + 1 end
  L.shrines[#L.shrines + 1] = {id = #L.shrines + 1, x = cx(approachStart + 3), y = (gh - 1) * T}
  L.shops[#L.shops + 1] = {id = #L.shops + 1, x = cx(approachStart + 9), y = (gh - 1) * T}

  -- Boss arena (gate behind you closes when the fight starts)
  local arenaFloor, AW = 19, 40
  L.arenaFloor = arenaFloor
  L.gateCol = x
  ground(x, arenaFloor); x = x + 1
  local arenaStart = x
  local pools = {}
  if st.boss == "leviatano" then pools = {{7, 10}, {18, 21}, {29, 32}} end
  for i = 1, AW do
    local water = false
    for _, pl in ipairs(pools) do if i >= pl[1] and i <= pl[2] then water = true end end
    if not water then ground(x, arenaFloor) end
    x = x + 1
  end
  L.pools = {}
  for _, pl in ipairs(pools) do
    L.pools[#L.pools + 1] = {x1 = (arenaStart - 1 + pl[1] - 1) * T, x2 = (arenaStart - 1 + pl[2]) * T}
  end
  L.exitDoorCol = x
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
  L.endX = L.arenaX
  if st.final then
    L.mapEnd = L.arenaEndX
  else
    -- beyond the portcullis: the waystone to the next chapter
    for _ = 1, 30 do ground(x, arenaFloor); x = x + 1 end
    L.exitX = L.arenaEndX + 64 + 10 * T
    L.exitY = (arenaFloor - 1) * T
    L.mapEnd = L.exitX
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
  -- Background skyline (outdoor chapters)
  if not st.interior then
    local kinds = st.id == "cantiere" and {"forgestack", "forgestack", "statue", "hall", "crucible", "dwarfgate", "lavafall"}
               or st.id == "laguna" and {"deadtree", "deadtree", "stilthut", "willow", "stilthut", "witchtower"}
               or st.id == "rovine" and {"ruinarch", "ruinarch", "elftree", "spire", "ruinarch", "brokentower"}
               or st.id == "monastero" and {"peak", "peak", "watchtower", "pine", "pine", "lodge"}
               or st.id == "porto" and {"galleon", "galleon", "lighthouse", "tavern", "cliff", "watchtower"}
               or {"keep", "keep", "cottage", "cottage", "windmill", "oak", "wizardtower"}
    local sizes = {
      keep = {60, 120, 180, 320}, cottage = {60, 110, 60, 110}, windmill = {40, 60, 120, 180},
      oak = {80, 140, 90, 170}, wizardtower = {30, 46, 200, 320},
      ruinarch = {80, 160, 110, 240}, elftree = {90, 160, 220, 380}, spire = {30, 50, 220, 380}, brokentower = {40, 70, 120, 240},
      forgestack = {40, 70, 180, 320}, statue = {70, 110, 200, 330}, hall = {120, 200, 110, 190},
      crucible = {60, 100, 80, 140}, dwarfgate = {110, 170, 150, 240}, lavafall = {30, 60, 200, 340},
      peak = {220, 420, 220, 400}, watchtower = {40, 60, 160, 260}, pine = {28, 48, 70, 150}, lodge = {70, 130, 50, 90},
      deadtree = {50, 100, 120, 230}, stilthut = {60, 100, 90, 140}, willow = {90, 150, 100, 170}, witchtower = {40, 60, 170, 260},
      galleon = {220, 340, 160, 240}, lighthouse = {30, 46, 200, 300}, tavern = {90, 150, 70, 120}, cliff = {140, 260, 120, 220},
    }
    local bx, far = -100, L.W * T * 0.5 + 1500
    while bx < far do
      local p = rng:random() < 0.5 and 0.15 or 0.4
      local kind = kinds[rng:random(1, #kinds)]
      local sz = sizes[kind]
      local w, h = rng:random(sz[1], sz[2]), rng:random(sz[3], sz[4])
      if p < 0.3 then h = math.floor(h * 1.1) end
      L.decor[#L.decor + 1] = {x = bx, w = w, h = h, p = p, kind = kind, lit = rng:random() < 0.5, seed = rng:random(1, 999)}
      bx = bx + rng:random(30, 110)
    end
    table.sort(L.decor, function(a, b) return a.p < b.p end)
  end
  -- interiors: sodium lamps every so often
  if st.id == "palazzo" or st.id == "basilica" then
    for c = 10, L.W - 4, 14 do L.torches[#L.torches + 1] = {x = cx(c), y = 5 * T} end
  end
  return L
end

return Level
