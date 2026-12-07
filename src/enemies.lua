-- Enemy AI. Every attack has a wind-up (e.tele holds its hit area) before it can hurt. Missiles and
-- ground attacks show their telegraph; body attacks (pounce, swoop, bash, fire breath) set
-- tele.hide and are read from the creature's wind-up pose instead,
-- and every hit can be parried. AI runs on the host only; clients receive snapshots.
-- Each kind has hurtboxes (D.enemies[k].boxes): blades, bolts and blasts hit those, and running
-- into one costs you its contact damage.
local U = require "src.util"
local D = require "src.data"
local Phys = require "src.physics"

local E = {}
local nextId = 0
function E.resetIds() nextId = 0 end

function E.new(kind, x, y, hpMul, elite)
  local d = D.enemies[kind]
  nextId = nextId + 1
  local hp = math.floor(d.hp * (hpMul or 1) * (elite and 1.8 or 1))
  local e = {id = nextId, kind = kind, w = d.w, h = d.h, hp = hp, maxHp = hp, vx = 0, vy = 0, kbx = 0,
             state = "idle", t = 0, face = -1, stun = 0, flash = 0, cd = 0.4 + love.math.random() * 0.8, elite = elite or nil}
  e.x, e.y = x - d.w / 2, y - d.h
  if d.flyer then e.homeY = e.y end
  return e
end

-- World-space hurtboxes, mirrored to the way the enemy faces.
function E.boxes(e)
  local d = D.enemies[e.kind]
  local out = {}
  for i, b in ipairs(d.boxes) do
    local ox = (e.face or 1) >= 0 and b[1] or (e.w - b[1] - b[3])
    out[i] = {e.x + ox, e.y + b[2], b[3], b[4]}
  end
  return out
end

function E.overlapsRect(e, x, y, w, h)
  for _, b in ipairs(E.boxes(e)) do
    if U.aabb(x, y, w, h, b[1], b[2], b[3], b[4]) then return true end
  end
  return false
end

function E.overlapsCircle(e, x, y, r)
  for _, b in ipairs(E.boxes(e)) do
    if U.circleRect(x, y, r, b[1], b[2], b[3], b[4]) then return true end
  end
  return false
end

-- Does a swing from (x, y) at angle a land on any hurtbox? Samples each box's corners, edge
-- midpoints, centre and the point nearest the swinger. Returns the point it landed on.
function E.arcHit(e, x, y, a, reach, arc)
  for _, b in ipairs(E.boxes(e)) do
    local bx, by, bw, bh = b[1], b[2], b[3], b[4]
    local pts = {
      {U.clamp(x, bx, bx + bw), U.clamp(y, by, by + bh)},
      {bx + bw / 2, by + bh / 2},
      {bx, by}, {bx + bw, by}, {bx, by + bh}, {bx + bw, by + bh},
      {bx + bw / 2, by}, {bx + bw / 2, by + bh}, {bx, by + bh / 2}, {bx + bw, by + bh / 2},
    }
    for _, p in ipairs(pts) do
      local dx, dy = p[1] - x, p[2] - y
      local d = math.sqrt(dx * dx + dy * dy)
      if d <= reach then
        if d < 12 then return p[1], p[2] end
        local diff = math.abs((U.atan2(dy, dx) - a + math.pi) % (2 * math.pi) - math.pi)
        if diff <= arc / 2 then return p[1], p[2] end
      end
    end
  end
  return nil
end

-- Riot Trooper's shield turns aside blows from the front (unless it's stunned).
function E.blocks(e, fromX, fromY)
  if e.kind ~= "shield" or (e.stun or 0) > 0 or e.state == "bash" then return false end
  if fromY < e.y - 6 then return false end -- strikes from above go over the shield
  local cx = e.x + e.w / 2
  return (fromX - cx) * (e.face or 1) > 0
end

-- gravity + tile collision, with knockback layered on top of the AI's own velocity
local function gravity(e, dt, game)
  e.vy = math.min(e.vy + 1800 * dt, 900)
  local own = e.vx
  e.vx = e.vx + e.kbx
  Phys.move(e, game.level, dt)
  if not e.wallHit then e.vx = own end
  e.kbx = e.kbx * math.max(0, 1 - dt * 9)
end

-- flyers drift with their own velocity plus knockback, kept inside the level
local function fly(e, dt, game)
  local L = game.level
  e.x = e.x + (e.vx + e.kbx) * dt
  e.kbx = e.kbx * math.max(0, 1 - dt * 9)
  e.y = U.clamp(e.y + e.vy * dt, 10, L.H * L.TILE - 160)
end

-- push from a melee hit
function E.knock(e, dir, force)
  local d = D.enemies[e.kind]
  if d.fixed then return end
  if d.heavy then force = force * 0.3 end
  e.kbx = dir * force
  if not d.flyer and force > 150 then e.vy = math.min(e.vy, -force * 0.35) end
end

local function patrol(e, speed, L)
  local aheadX = e.face > 0 and (e.x + e.w + 2) or (e.x - 2)
  if e.onGround and (not L:anyAtPixel(aheadX, e.y + e.h + 4) or L:solidAtPixel(aheadX, e.y + e.h - 4)) then
    e.face = -e.face
  end
  e.vx = speed * e.face
end

local function edgeAhead(e, L)
  local aheadX = e.face > 0 and (e.x + e.w + 4) or (e.x - 4)
  return e.onGround and not L:anyAtPixel(aheadX, e.y + e.h + 4)
end

function E.update(e, dt, game)
  e.flash = math.max(0, e.flash - dt)
  if e.frozen then e.frozen = e.frozen - dt; if e.frozen <= 0 then e.frozen = nil end end
  if e.burn then
    e.burn.t = e.burn.t - dt
    game:damageEnemy(e, e.burn.dps * dt, e.burn.by, true)
    if e.burn.t <= 0 then e.burn = nil end
    if e.dead then return end
  end
  local d = D.enemies[e.kind]
  if e.stun > 0 then
    e.stun = e.stun - dt
    e.tele, e.vx = nil, 0
    if d.flyer then e.vy = 0; fly(e, dt, game) else gravity(e, dt, game) end
    if e.stun <= 0 then e.state, e.cd = "idle", 0.6 end
    return
  end
  e.t = e.t - dt
  e.cd = e.cd - dt
  E[e.kind](e, dt, game)
end

-- Iron Hound: prowls, crouches (red lane shows its pounce), then pounces.
function E.crawler(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  if e.state == "idle" or e.state == "patrol" then
    e.state = "patrol"
    patrol(e, 75, L)
    local p = game:nearestPlayer(cx, cy, 280)
    if p and e.cd <= 0 and math.abs(p:cy() - cy) < 70 and L:los(cx, cy, p:cx(), p:cy()) then
      e.face = p:cx() > cx and 1 or -1
      e.state, e.t, e.vx = "wind", 0.6, 0
      local len = 200
      e.tele = {k = "rect", x = e.face > 0 and e.x or e.x - len, y = e.y - 6, w = e.w + len, h = e.h + 6, p = 0, hide = true}
    end
  elseif e.state == "wind" then
    e.vx = 0
    e.tele.p = U.clamp(1 - e.t / 0.6, 0, 1)
    if e.t <= 0 then e.state, e.t, e.tele = "lunge", 0.36, nil end
  elseif e.state == "lunge" then
    e.vx = 560 * e.face
    game:hurtPlayersInRect(e.x, e.y, e.w, e.h, 16, e)
    if e.t <= 0 or e.wallHit or edgeAhead(e, L) then e.state, e.t, e.vx = "recover", 0.7, 0 end
  elseif e.state == "recover" then
    e.vx = 0
    if e.t <= 0 then e.state, e.cd = "patrol", 1.0 end
  end
  gravity(e, dt, game)
end

-- Gas Rifleman: shoulders his rifle while a sight line tracks you, locks (line flashes), then fires.
function E.spitter(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + 10
  if e.state == "idle" then
    local p = game:nearestPlayer(cx, cy, 560)
    if p and e.cd <= 0 and L:los(cx, cy, p:cx(), p:cy()) then
      e.state, e.t, e.target = "aim", 0.95, p.id
      e.aimA = U.atan2(p:cy() - cy, p:cx() - cx)
    end
  elseif e.state == "aim" then
    local p = game:playerById(e.target)
    if e.t > 0.35 and p and p.alive then e.aimA = U.atan2(p:cy() - cy, p:cx() - cx) end
    e.face = math.cos(e.aimA) >= 0 and 1 or -1
    local ex, ey = L:raycast(cx, cy, e.aimA, 800)
    e.tele = {k = "line", x1 = cx, y1 = cy, x2 = ex, y2 = ey, p = U.clamp(1 - e.t / 0.95, 0, 1), lock = e.t <= 0.35}
    if e.t <= 0 then
      game:spawnEnemyShot(cx, cy, e.aimA, 560, 14, 6, e.id)
      e.state, e.cd, e.tele = "idle", 1.4 + love.math.random() * 0.6, nil
    end
  end
  e.vx = 0
  gravity(e, dt, game)
end

-- Drop Drone: hovers above you, marks a column, then drops its payload.
function E.shade(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  e.bob = (e.bob or 0) + dt
  if e.state == "idle" then
    local p = game:nearestPlayer(cx, cy, 700)
    if p then
      local dx, dy = p:cx() - cx, (p:cy() - 140) - cy
      local d = math.sqrt(dx * dx + dy * dy)
      if d > 10 then e.vx, e.vy = dx / d * 125, dy / d * 125 else e.vx, e.vy = 0, 0 end
      e.face = dx > 0 and 1 or -1
      if e.cd <= 0 and math.abs(p:cx() - cx) < 240 then
        e.state, e.t, e.target, e.markX = "mark", 1.0, p.id, p:cx()
      end
    else
      e.vx, e.vy = 0, math.sin(e.bob * 2) * 20
    end
  elseif e.state == "mark" then
    e.vx, e.vy = 0, 0
    local tp = game:playerById(e.target)
    if e.t > 0.45 and tp and tp.alive then e.markX = U.lerp(e.markX, tp:cx(), math.min(1, dt * 6)) end
    local gy = L:groundBelow(e.markX, cy) or (L.H * L.TILE)
    e.tele = {k = "rect", x = e.markX - 26, y = cy, w = 52, h = math.max(8, gy - cy), p = U.clamp(1 - e.t, 0, 1), lock = e.t <= 0.45, hide = true}
    if e.t <= 0 then
      local t = e.tele
      game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 18, e)
      game:fxEvent({k = "strike", x = t.x, y = t.y, w = t.w, h = t.h})
      e.state, e.cd, e.tele = "idle", 2.4, nil
    end
  end
  fly(e, dt, game)
end

-- Shock Trooper: heaves his sledge overhead (shockwave zone both sides), then slams.
function E.brute(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  if e.state == "idle" or e.state == "patrol" then
    e.state = "patrol"
    patrol(e, 45, L)
    local p = game:nearestPlayer(cx, cy, 300)
    if p and e.cd <= 0 and math.abs(p:cy() - cy) < 120 then
      e.face = p:cx() > cx and 1 or -1
      e.state, e.t, e.vx = "raise", 0.9, 0
      local feet = e.y + e.h
      e.tele = {k = "rect", x = e.x - 170, y = feet - 46, w = e.w + 340, h = 50, p = 0}
    end
  elseif e.state == "raise" then
    e.vx = 0
    e.tele.p = U.clamp(1 - e.t / 0.9, 0, 1)
    if e.t <= 0 then
      local t = e.tele
      game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 26, e)
      if e.stun <= 0 then
        game:fxEvent({k = "shake", a = 7})
        game:fxEvent({k = "boom", x = cx, y = e.y + e.h, r = 120})
        e.state, e.t = "recover", 1.1
      end
      e.tele = nil
    end
  elseif e.state == "recover" then
    e.vx = 0
    if e.t <= 0 then e.state, e.cd = "patrol", 1.2 end
  end
  gravity(e, dt, game)
end

-- lob a shell so it lands at (tx, ty) after T seconds
local function lob(game, e, x, y, tx, ty, T, dmg, r)
  local g = 900
  local vx = (tx - x) / T
  local vy = (ty - 6 - y - 0.5 * g * T * T) / T
  game.eshots[#game.eshots + 1] = {x = x, y = y, vx = vx, vy = vy, r = 8, dmg = dmg, life = T, isShot = true, g = g,
                                   explode = r, ownerId = e.id, bomb = true}
end

-- Grenadier: pulls a pin while a blast circle marks where the grenade will land, then lobs it.
function E.bomber(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + 8
  if e.state == "idle" then
    local p = game:nearestPlayer(cx, cy, 480)
    if p and e.cd <= 0 then
      e.state, e.t, e.target = "aim", 0.85, p.id
      e.tx, e.ty = p:cx(), (L:groundBelow(p:cx(), p.y) or (p.y + p.h))
    end
  elseif e.state == "aim" then
    local p = game:playerById(e.target)
    if e.t > 0.35 and p and p.alive then
      e.tx = U.lerp(e.tx, p:cx(), math.min(1, dt * 8))
      e.ty = L:groundBelow(e.tx, p.y) or e.ty
    end
    e.face = e.tx >= cx and 1 or -1
    e.tele = {k = "circle", x = e.tx, y = e.ty, r = 64, p = U.clamp(1 - e.t / 0.85, 0, 1) * 0.6, lock = e.t <= 0.35}
    if e.t <= 0 then
      lob(game, e, cx, cy, e.tx, e.ty, 0.85, 20, 64)
      e.state, e.t = "throw", 0.85
      e.tele.lock = true
    end
  elseif e.state == "throw" then
    e.tele.p = U.clamp(0.6 + (1 - e.t / 0.85) * 0.4, 0, 1)
    if e.t <= 0 then e.state, e.cd, e.tele = "idle", 2.0 + love.math.random(), nil end
  end
  e.vx = 0
  gravity(e, dt, game)
end

-- Sentry Gun: swivels onto you (tracking line), locks, then rattles off a three-round burst.
function E.turret(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + 9
  e.aimA = e.aimA or (e.face > 0 and 0 or math.pi)
  if e.state == "idle" then
    local p = game:nearestPlayer(cx, cy, 540)
    if p and e.cd <= 0 and L:los(cx, cy, p:cx(), p:cy()) then
      e.state, e.t, e.target = "aim", 0.9, p.id
    end
  elseif e.state == "aim" then
    local p = game:playerById(e.target)
    if e.t > 0.3 and p and p.alive then
      local want = U.atan2(p:cy() - cy, p:cx() - cx)
      local diff = (want - e.aimA + math.pi) % (2 * math.pi) - math.pi
      e.aimA = e.aimA + U.clamp(diff, -dt * 5, dt * 5)
    end
    e.face = math.cos(e.aimA) >= 0 and 1 or -1
    local ex, ey = L:raycast(cx, cy, e.aimA, 800)
    e.tele = {k = "line", x1 = cx, y1 = cy, x2 = ex, y2 = ey, w = 10, p = U.clamp(1 - e.t / 0.9, 0, 1), lock = e.t <= 0.3}
    if e.t <= 0 then e.state, e.t, e.shots, e.tele = "fire", 0, 3, nil end
  elseif e.state == "fire" then
    if e.t <= 0 then
      game:spawnEnemyShot(cx + math.cos(e.aimA) * 18, cy + math.sin(e.aimA) * 18, e.aimA + (love.math.random() - 0.5) * 0.05, 660, 9, 5, e.id)
      e.shots, e.t = e.shots - 1, 0.1
      if e.shots <= 0 then e.state, e.cd = "idle", 1.5 + love.math.random() * 0.5 end
    end
  end
  e.vx = 0
  gravity(e, dt, game)
end

-- Mortar Nest: two blast circles bloom on the ground around you, then the shells come down.
function E.mortar(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + 4
  if e.state == "idle" then
    local p = game:nearestPlayer(cx, cy, 760)
    if p and e.cd <= 0 then
      e.state, e.t, e.target = "aim", 1.1, p.id
      e.marks = {{x = p:cx()}, {x = p:cx() + (love.math.random() < 0.5 and -1 or 1) * (80 + love.math.random() * 40)}}
    end
  elseif e.state == "aim" then
    local p = game:playerById(e.target)
    if e.t > 0.4 and p and p.alive then
      local dx = p:cx() - e.marks[1].x
      for _, m in ipairs(e.marks) do m.x = m.x + dx * math.min(1, dt * 5) end
    end
    e.face = e.marks[1].x >= cx and 1 or -1
    local tl = {}
    for i, m in ipairs(e.marks) do
      m.y = L:groundBelow(m.x, p and p.y or e.y) or (e.y + e.h)
      tl[i] = {k = "circle", x = m.x, y = m.y, r = 58, p = U.clamp(1 - e.t / 1.1, 0, 1) * 0.6, lock = e.t <= 0.4}
    end
    e.tele = {k = "multi", list = tl}
    if e.t <= 0 then
      for _, m in ipairs(e.marks) do lob(game, e, cx, cy, m.x, m.y, 1.0, 18, 58) end
      e.state, e.t = "fired", 1.0
      game:fxEvent({k = "boom", x = cx, y = cy, r = 30})
    end
  elseif e.state == "fired" then
    for _, t in ipairs(e.tele.list) do t.p = U.clamp(0.6 + (1 - e.t) * 0.4, 0, 1); t.lock = true end
    if e.t <= 0 then e.state, e.cd, e.tele = "idle", 2.6 + love.math.random(), nil end
  end
  e.vx = 0
  gravity(e, dt, game)
end

-- Gunship: a big armoured airship drone. Carpet-bombs a row of columns, or rakes the ground with a fan of shots.
function E.gunship(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  e.bob = (e.bob or 0) + dt
  local p = game:nearestPlayer(cx, cy, 900)
  if e.state == "idle" then
    if p then
      local tx, ty = p:cx() - e.face * 60, p:cy() - 190
      local dx, dy = tx - cx, ty - cy
      local d = math.sqrt(dx * dx + dy * dy)
      if d > 12 then e.vx, e.vy = dx / d * 70, dy / d * 70 else e.vx, e.vy = 0, 0 end
      if math.abs(p:cx() - cx) > 40 then e.face = p:cx() > cx and 1 or -1 end
      if e.cd <= 0 and math.abs(p:cx() - cx) < 340 then
        e.vx, e.vy = 0, 0
        if (e.n or 0) % 2 == 0 then
          local tl = {}
          for i = 0, 2 do
            local x = p:cx() + (i - 1) * 78
            local gy = L:groundBelow(x, cy + 20) or (L.H * L.TILE)
            tl[#tl + 1] = {k = "rect", x = x - 24, y = cy + 20, w = 48, h = math.max(8, gy - cy - 20), p = 0}
          end
          e.tele = {k = "multi", list = tl}
          e.state, e.t = "carpet", 1.1
        else
          local base = U.atan2(p:cy() - cy, p:cx() - cx)
          local tl = {}
          for i = -2, 2 do
            local a = base + i * 0.2
            local ex, ey = L:raycast(cx, cy + 14, a, 700)
            tl[#tl + 1] = {k = "line", x1 = cx, y1 = cy + 14, x2 = ex, y2 = ey, p = 0, a = a}
          end
          e.tele = {k = "multi", list = tl}
          e.state, e.t = "volley", 0.9
        end
        e.n = (e.n or 0) + 1
      end
    else
      e.vx, e.vy = 0, math.sin(e.bob) * 12
    end
  elseif e.state == "carpet" then
    e.vx, e.vy = 0, 0
    for _, t in ipairs(e.tele.list) do t.p = U.clamp(1 - e.t / 1.1, 0, 1); t.lock = e.t < 0.35 end
    if e.t <= 0 then
      for _, t in ipairs(e.tele.list) do
        game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 20, e)
        game:fxEvent({k = "strike", x = t.x, y = t.y, w = t.w, h = t.h})
      end
      game:fxEvent({k = "shake", a = 6})
      e.state, e.cd, e.tele = "idle", 2.4, nil
    end
  elseif e.state == "volley" then
    e.vx, e.vy = 0, 0
    for _, t in ipairs(e.tele.list) do t.p = U.clamp(1 - e.t / 0.9, 0, 1); t.lock = e.t < 0.3 end
    if e.t <= 0 then
      for _, t in ipairs(e.tele.list) do game:spawnEnemyShot(cx, cy + 14, t.a, 430, 11, 6, e.id) end
      e.state, e.cd, e.tele = "idle", 2.2, nil
    end
  end
  e.vy = e.vy + math.sin(e.bob * 1.5) * 6 * dt
  fly(e, dt, game)
end

-- Riot Trooper: walls up behind a steel shield; shoves forward with a shield bash.
function E.shield(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  local p = game:nearestPlayer(cx, cy, 300)
  if e.state == "idle" or e.state == "patrol" then
    e.state = "patrol"
    if p and math.abs(p:cy() - cy) < 90 then
      e.face = p:cx() > cx and 1 or -1
      e.vx = (math.abs(p:cx() - cx) > 70 and not edgeAhead(e, L)) and 55 * e.face or 0
      if e.cd <= 0 and math.abs(p:cx() - cx) < 150 then
        e.state, e.t, e.vx = "brace", 0.7, 0
        e.tele = {k = "rect", x = e.face > 0 and e.x + e.w or e.x - 110, y = e.y + 4, w = 110, h = e.h - 4, p = 0, hide = true}
      end
    else
      patrol(e, 40, L)
    end
  elseif e.state == "brace" then
    e.vx = 0
    e.tele.p = U.clamp(1 - e.t / 0.7, 0, 1)
    if e.t <= 0 then e.state, e.t, e.tele = "bash", 0.28, nil end
  elseif e.state == "bash" then
    e.vx = 430 * e.face
    local hx = e.face > 0 and e.x + e.w - 4 or e.x - 10
    game:hurtPlayersInRect(hx, e.y + 4, 14, e.h - 4, 16, e)
    if e.t <= 0 or e.wallHit or edgeAhead(e, L) then e.state, e.t, e.vx = "recover", 0.8, 0 end
  elseif e.state == "recover" then
    e.vx = 0
    if e.t <= 0 then e.state, e.cd = "patrol", 1.3 end
  end
  gravity(e, dt, game)
end

-- Sapper: sprints at you with a satchel charge, arms it (blast circle), then goes up.
-- Kill one first and the charge cooks off among its friends instead.
function E.sapper(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  if e.state == "idle" or e.state == "patrol" or e.state == "run" then
    local p = game:nearestPlayer(cx, cy, 380)
    if p and L:los(cx, cy, p:cx(), p:cy()) and math.abs(p:cy() - cy) < 100 then
      e.state = "run"
      e.face = p:cx() > cx and 1 or -1
      e.vx = edgeAhead(e, L) and 0 or 165 * e.face
      if math.abs(p:cx() - cx) < 46 then
        e.state, e.t, e.vx = "arm", 0.8, 0
        e.tele = {k = "circle", x = cx, y = cy, r = 74, p = 0}
      end
    else
      e.state = "patrol"
      patrol(e, 50, L)
    end
  elseif e.state == "arm" then
    e.vx = 0
    e.tele.x, e.tele.y = cx, cy
    e.tele.p = U.clamp(1 - e.t / 0.8, 0, 1)
    e.tele.lock = e.t < 0.25
    if e.t <= 0 then
      game:hurtPlayersInCircle(cx, cy, 74, 26, e)
      game:fxEvent({k = "boom", x = cx, y = cy, r = 80, c = 1})
      game:fxEvent({k = "shake", a = 6})
      e.selfDestruct = true
      game:damageEnemy(e, e.hp + 1, nil)
      return
    end
  end
  gravity(e, dt, game)
end

-- Flametrooper: opens the valve (a lane of fire ahead lights up), then hoses it for a second.
function E.flamer(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  local reach = 150
  if e.state == "idle" or e.state == "patrol" then
    e.state = "patrol"
    patrol(e, 50, L)
    local p = game:nearestPlayer(cx, cy, 200)
    if p and e.cd <= 0 and math.abs(p:cy() - cy) < 60 then
      e.face = p:cx() > cx and 1 or -1
      e.state, e.t, e.vx = "wind", 0.7, 0
      e.tele = {k = "rect", x = e.face > 0 and e.x + e.w - 4 or e.x - reach + 4, y = e.y + 6, w = reach, h = 34, p = 0, hide = true}
    end
  elseif e.state == "wind" then
    e.vx = 0
    e.tele.p = U.clamp(1 - e.t / 0.7, 0, 1)
    if e.t <= 0 then e.state, e.t = "spray", 1.0; e.tele.on = true end
  elseif e.state == "spray" then
    e.vx = 0
    local t = e.tele
    t.x = e.face > 0 and e.x + e.w - 4 or e.x - reach + 4
    t.y = e.y + 6
    game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 7, e)
    if e.t <= 0 then e.state, e.t, e.tele = "recover", 0.9, nil end
  elseif e.state == "recover" then
    e.vx = 0
    if e.t <= 0 then e.state, e.cd = "patrol", 1.4 end
  end
  gravity(e, dt, game)
end

----------------------------------------------------------------------------- drawing
local sin, cos, pi = math.sin, math.cos, math.pi

-- two little legs with boots / feet
local function legs(g, x, y, h, col, run, c1, c2)
  c1 = c1 or {0.3, 0.22, 0.14}
  c2 = c2 or {0.16, 0.11, 0.07}
  col(c1[1], c1[2], c1[3])
  g.rectangle("fill", x - 6 + run, y, 5, h)
  g.rectangle("fill", x + 1 - run, y, 5, h)
  col(c2[1], c2[2], c2[3])
  g.rectangle("fill", x - 7 + run, y + h - 3, 7, 3)
  g.rectangle("fill", x + 0 - run, y + h - 3, 7, 3)
end

-- a goblin / kobold head: big pointed ears, glowing eyes
local function goblinHead(g, x, y, f, col, skin, eye, hood)
  col(skin[1], skin[2], skin[3])
  g.polygon("fill", x - f * 4, y - 2, x - f * 14, y - 8, x - f * 6, y + 2)
  g.polygon("fill", x + f * 3, y - 3, x + f * 12, y - 10, x + f * 6, y + 1)
  g.circle("fill", x, y, 6.5)
  g.polygon("fill", x + f * 4, y - 1, x + f * 11, y + 2, x + f * 4, y + 4)
  g.setColor(eye)
  g.circle("fill", x + f * 3, y - 1, 1.8)
  if hood then
    col(hood[1], hood[2], hood[3])
    g.arc("fill", "pie", x - f * 1, y - 1, 8, pi, 2 * pi)
  end
end

local function bone(g, x1, y1, x2, y2)
  g.setLineWidth(2.5)
  g.line(x1, y1, x2, y2)
  g.setLineWidth(1)
  g.circle("fill", x1, y1, 2)
  g.circle("fill", x2, y2, 2)
end

function E.draw(e, time)
  local g = love.graphics
  local x, y, w, h = e.x, e.y, e.w, e.h
  local cx = x + w / 2
  local fl = (e.flash or 0) > 0
  local function col(r, gg, b, a) if fl then g.setColor(1, 1, 1, a or 1) else g.setColor(r, gg, b, a or 1) end end
  local winding = e.state == "wind" or e.state == "aim" or e.state == "mark" or e.state == "raise"
                  or e.state == "brace" or e.state == "arm" or e.state == "carpet" or e.state == "volley"
  local sh = winding and sin(time * 60) * 1.2 or 0
  local f = e.face or 1
  local eye = winding and {1, 0.25, 0.15} or {1, 0.85, 0.3}
  if e.elite then eye = {0.75, 0.5, 1} end
  local run = (math.abs(e.vx or 0) > 5) and sin(time * 14 + e.id) * 2.5 or 0
  if e.elite then
    -- elites: a violet aura and a little crown
    g.setColor(0.65, 0.4, 1, 0.22 + sin(time * 6 + e.id) * 0.1)
    g.ellipse("fill", cx, y + h, w * 0.8, 6)
  end

  if e.kind == "crawler" then
    -- Shadow Wolf: a smoky black wolf with burning eyes
    local r2 = sin(time * 16 + e.id) * 3
    col(0.1, 0.09, 0.14)
    g.setLineWidth(3)
    g.line(x + 6 + sh, y + 12, x + 4 + r2, y + h)
    g.line(x + 11 + sh, y + 12, x + 13 - r2, y + h)
    g.line(x + w - 11 + sh, y + 12, x + w - 13 + r2, y + h)
    g.line(x + w - 6 + sh, y + 12, x + w - 4 - r2, y + h)
    g.setLineWidth(1)
    -- tail
    g.polygon("fill", cx - f * 10 + sh, y + 7, cx - f * 22, y + 1 + sin(time * 9) * 3, cx - f * 18, y + 9)
    col(0.14, 0.12, 0.2)
    g.ellipse("fill", cx + sh, y + 10, 12, 6)
    -- head and snout
    g.polygon("fill", cx + f * 6 + sh, y + 3, cx + f * 16 + sh, y + 2, cx + f * 23 + sh, y + 8, cx + f * 15 + sh, y + 13, cx + f * 6 + sh, y + 13)
    g.polygon("fill", cx + f * 8 + sh, y + 4, cx + f * 10 + sh, y - 4, cx + f * 13 + sh, y + 3)
    -- smoke wisps
    for i = 1, 3 do
      local k = (time * 1.5 + i / 3 + e.id * 0.1) % 1
      g.setColor(0.25, 0.15, 0.35, 0.5 * (1 - k))
      g.circle("fill", cx - f * (6 + k * 10), y + 4 - k * 12, 3 + k * 4)
    end
    g.setColor(eye)
    g.circle("fill", cx + f * 15 + sh, y + 6, 2)
    if winding then
      g.setColor(0.95, 0.95, 0.9)
      g.polygon("fill", cx + f * 17 + sh, y + 10, cx + f * 19 + sh, y + 13, cx + f * 21 + sh, y + 10)
    end
  elseif e.kind == "spitter" then
    -- Goblin Archer: green skin, leather hood, a shortbow drawn at you
    legs(g, cx, y + 26, 8, col, run)
    col(0.36, 0.26, 0.16)
    g.polygon("fill", cx - 7, y + 12, cx + 7, y + 12, cx + 9, y + 30, cx - 9, y + 30)
    col(0.25, 0.18, 0.11)
    g.rectangle("fill", cx - 8, y + 20, 16, 2.5)
    col(0.5, 0.35, 0.2)
    g.rectangle("fill", cx - f * 9 - 2, y + 12, 4, 14, 2, 2)
    goblinHead(g, cx + sh, y + 7, f, col, {0.42, 0.62, 0.28}, eye, {0.3, 0.22, 0.14})
    local a = e.aimA or (f > 0 and 0.2 or pi - 0.2)
    if e.state ~= "aim" then a = f > 0 and 0.5 or pi - 0.5 end
    local hx, hy = cx + f * 4, y + 18
    local ca, sa = cos(a), sin(a)
    -- the bow: an arc perpendicular to the aim
    g.setColor(0.45, 0.3, 0.16)
    g.setLineWidth(2)
    g.arc("line", "open", hx, hy, 11, a - 1.2, a + 1.2)
    g.setLineWidth(1)
    local draw = e.state == "aim" and 6 or 1
    g.setColor(0.85, 0.82, 0.7)
    g.line(hx + cos(a - 1.2) * 11, hy + sin(a - 1.2) * 11, hx - ca * draw, hy - sa * draw, hx + cos(a + 1.2) * 11, hy + sin(a + 1.2) * 11)
    if e.state == "aim" then
      g.setColor(0.3, 0.22, 0.15)
      g.line(hx - ca * draw, hy - sa * draw, hx + ca * 16, hy + sa * 16)
      g.setColor(0.8, 0.82, 0.85)
      g.circle("fill", hx + ca * 16, hy + sa * 16, 1.5)
    end
  elseif e.kind == "shade" then
    -- Wraith: a tattered hooded spirit, skeletal hands, no legs
    local bob = sin(time * 3 + e.id) * 3
    local yy = y + bob
    col(0.2, 0.22, 0.3, 0.92)
    g.polygon("fill", cx - 10, yy + 6, cx + 10, yy + 6, cx + 13, yy + 20, cx + 6 + sin(time * 6) * 3, yy + 30,
      cx + sin(time * 5 + 1) * 3, yy + 24, cx - 6 + sin(time * 7) * 3, yy + 31, cx - 13, yy + 20)
    col(0.14, 0.15, 0.22)
    g.circle("fill", cx, yy + 8, 9)
    g.setColor(0.02, 0.02, 0.05)
    g.circle("fill", cx + f * 2, yy + 9, 6)
    g.setColor(eye[1] * 0.6 + 0.3, eye[2] * 0.4 + 0.5, 1)
    g.circle("fill", cx + f * 0.5, yy + 8, 1.5)
    g.circle("fill", cx + f * 4, yy + 8, 1.5)
    col(0.78, 0.78, 0.82)
    local reach = winding and 6 or 0
    g.setLineWidth(1.5)
    g.line(cx + f * 10, yy + 14, cx + f * (16 + reach), yy + 16)
    g.line(cx + f * (16 + reach), yy + 16, cx + f * (19 + reach), yy + 14)
    g.line(cx + f * (16 + reach), yy + 16, cx + f * (19 + reach), yy + 18)
    g.setLineWidth(1)
  elseif e.kind == "brute" then
    -- Ogre: hulking, grey-green, a loincloth and a spiked club
    local raise = e.state == "raise"
    legs(g, cx, y + 34, 14, col, run * 0.6, {0.42, 0.5, 0.36}, {0.3, 0.22, 0.14})
    col(0.46, 0.55, 0.4)
    g.ellipse("fill", cx + sh, y + 26, w / 2 - 1, 13)
    col(0.5, 0.36, 0.22)
    g.rectangle("fill", x + 6 + sh, y + 30, w - 12, 8, 2, 2)
    col(0.38, 0.27, 0.16)
    g.rectangle("fill", x + 6 + sh, y + 29, w - 12, 2)
    col(0.42, 0.5, 0.36)
    g.circle("fill", cx + f * 3 + sh, y + 9, 9)
    g.setColor(eye)
    g.circle("fill", cx + f * 7 + sh, y + 7, 1.8)
    col(0.92, 0.9, 0.82)
    g.polygon("fill", cx + f * 5 + sh, y + 13, cx + f * 6 + sh, y + 9, cx + f * 7 + sh, y + 13)
    g.polygon("fill", cx + f * 9 + sh, y + 13, cx + f * 10 + sh, y + 9, cx + f * 11 + sh, y + 13)
    local hx, hy = cx + f * 14, y + 22
    local ang = raise and (-pi / 2 - f * 0.4) or (f > 0 and 0.4 or pi - 0.4)
    local ex, ey = hx + cos(ang) * 30, hy + sin(ang) * 30
    col(0.46, 0.55, 0.4)
    g.circle("fill", hx, hy, 5)
    g.setLineWidth(5)
    g.setColor(0.42, 0.28, 0.16)
    g.line(hx, hy, ex, ey)
    g.setLineWidth(1)
    col(0.45, 0.3, 0.17)
    g.circle("fill", ex, ey, 8)
    g.setColor(0.75, 0.75, 0.8)
    for k = 0, 4 do
      local a = k * pi * 2 / 5 + ang
      g.polygon("fill", ex + cos(a) * 7, ey + sin(a) * 7, ex + cos(a + 0.25) * 11, ey + sin(a + 0.25) * 11, ex + cos(a + 0.5) * 7, ey + sin(a + 0.5) * 7)
    end
  elseif e.kind == "bomber" then
    -- Kobold Alchemist: a scaly little lizard-man with goggles and a bandolier of flasks
    legs(g, cx, y + 26, 8, col, run, {0.62, 0.32, 0.2}, {0.4, 0.2, 0.12})
    col(0.4, 0.3, 0.42)
    g.rectangle("fill", cx - 8, y + 12, 16, 16, 3, 3)
    col(0.28, 0.2, 0.14)
    g.line(cx - 8, y + 13, cx + 8, y + 26)
    for k = 0, 2 do
      g.setColor(({{0.4, 0.9, 0.3}, {0.9, 0.3, 0.3}, {0.4, 0.6, 1}})[k + 1])
      g.circle("fill", cx - 5 + k * 5, y + 16 + k * 4, 2)
    end
    col(0.62, 0.32, 0.2)
    g.circle("fill", cx + sh, y + 7, 6)
    g.polygon("fill", cx + f * 3 + sh, y + 4, cx + f * 12 + sh, y + 7, cx + f * 3 + sh, y + 11)
    g.polygon("fill", cx - f * 2 + sh, y + 2, cx - f * 8 + sh, y - 4, cx - f * 1 + sh, y - 1)
    g.setColor(0.85, 0.7, 0.3)
    g.circle("fill", cx + f * 3 + sh, y + 5, 2.4)
    g.setColor(eye)
    g.circle("fill", cx + f * 3 + sh, y + 5, 1.2)
    if e.state == "aim" then
      local bx, by = cx - f * 10, y + 2
      g.setColor(0.62, 0.32, 0.2)
      g.setLineWidth(2)
      g.line(cx - f * 4, by + 12, bx, by)
      g.setLineWidth(1)
      g.setColor(0.35, 0.8, 0.3)
      g.circle("fill", bx, by - 3, 5)
      g.setColor(0.7, 0.85, 0.95)
      g.rectangle("fill", bx - 1.5, by - 11, 3, 5)
      g.setColor(0.6, 1, 0.5, 0.6 + 0.4 * sin(time * 30))
      g.circle("fill", bx, by - 13, 2)
    end
  elseif e.kind == "turret" then
    -- Eye Totem: a carved stone post crowned by a great floating eye
    col(0.42, 0.4, 0.38)
    g.polygon("fill", cx - 11, y + h, cx - 8, y + 16, cx + 8, y + 16, cx + 11, y + h)
    col(0.32, 0.3, 0.29)
    g.rectangle("fill", cx - 9, y + 20, 18, 3)
    g.setColor(0.6, 0.45, 1, 0.7)
    g.polygon("line", cx, y + 23, cx + 3, y + 26, cx, y + 29, cx - 3, y + 26)
    local a = e.aimA or (f > 0 and 0 or pi)
    local ey = y + 9 + sin(time * 2 + e.id) * 1.5
    g.setBlendMode("add")
    g.setColor(0.25, 0.08, 0.05)
    g.circle("fill", cx, ey, 18)
    g.setBlendMode("alpha")
    col(0.9, 0.86, 0.8)
    g.ellipse("fill", cx, ey, 13, 9)
    local px, py = cx + cos(a) * 5, ey + sin(a) * 3
    g.setColor(e.state == "fire" and {1, 0.3, 0.1} or eye)
    g.circle("fill", px, py, 5)
    g.setColor(0.05, 0.02, 0.02)
    g.ellipse("fill", px, py, 1.6, 4)
    col(0.36, 0.34, 0.33)
    g.arc("fill", "pie", cx, ey + 1, 14, pi + 0.25, 2 * pi - 0.25)
  elseif e.kind == "mortar" then
    -- Goblin Catapult: a wooden frame and a throwing arm with a boulder
    col(0.45, 0.3, 0.17)
    g.rectangle("fill", x + 2, y + h - 10, w - 4, 6, 2, 2)
    g.polygon("fill", cx - 8, y + h - 10, cx - 2, y + 6, cx + 2, y + 6, cx + 8, y + h - 10)
    col(0.3, 0.2, 0.12)
    g.circle("fill", x + 8, y + h - 3, 4)
    g.circle("fill", x + w - 8, y + h - 3, 4)
    local cocked = e.state == "aim" or e.state == "mark" or winding
    local ang = cocked and (f > 0 and pi + 0.3 or -0.3) or (f > 0 and -pi / 2 + 0.5 or -pi / 2 - 0.5)
    local ax, ay = cx, y + 10
    g.setLineWidth(4)
    g.setColor(0.52, 0.36, 0.2)
    g.line(ax, ay, ax + cos(ang) * 22, ay + sin(ang) * 22)
    g.setLineWidth(1)
    col(0.5, 0.48, 0.46)
    g.circle("fill", ax + cos(ang) * 22, ay + sin(ang) * 22, 5)
    g.setColor(eye)
    g.circle("fill", cx, y + h - 14, 1.6)
  elseif e.kind == "gunship" then
    -- Wyvern: leathery wings, a long neck and a barbed tail
    local bob = sin(time * 1.6 + e.id) * 2
    local yy = y + bob
    local flap = sin(time * 6 + e.id)
    col(0.32, 0.45, 0.36)
    -- far wing
    g.polygon("fill", cx - f * 4, yy + 12, cx - f * 26, yy - 8 - flap * 10, cx + f * 6, yy + 6)
    -- tail
    g.setLineWidth(5)
    g.line(cx - f * 18, yy + 18, cx - f * 34, yy + 22, cx - f * 44, yy + 16 + sin(time * 3) * 4)
    g.setLineWidth(1)
    g.polygon("fill", cx - f * 44, yy + 10, cx - f * 50, yy + 16, cx - f * 44, yy + 22)
    -- body
    col(0.3, 0.5, 0.38)
    g.ellipse("fill", cx, yy + 18, 22, 11)
    col(0.65, 0.6, 0.42)
    g.ellipse("fill", cx + f * 2, yy + 22, 16, 5)
    -- neck and head
    col(0.3, 0.5, 0.38)
    g.setLineWidth(7)
    g.line(cx + f * 14, yy + 14, cx + f * 26, yy + 6)
    g.setLineWidth(1)
    g.polygon("fill", cx + f * 22, yy + 1, cx + f * 38, yy + 6, cx + f * 22, yy + 12)
    g.polygon("fill", cx + f * 24, yy + 2, cx + f * 20, yy - 6, cx + f * 28, yy + 2)
    g.setColor(eye)
    g.circle("fill", cx + f * 28, yy + 5, 1.8)
    if e.state == "carpet" or e.state == "volley" then
      g.setColor(1, 0.5, 0.1, 0.8)
      g.circle("fill", cx + f * 38, yy + 7, 3 + sin(time * 30))
    end
    -- legs and near wing
    col(0.25, 0.4, 0.3)
    g.line(cx - 6, yy + 26, cx - 8, yy + 34)
    g.line(cx + 6, yy + 26, cx + 4, yy + 34)
    col(0.36, 0.55, 0.42)
    g.polygon("fill", cx - f * 2, yy + 14, cx - f * 18, yy - 14 - flap * 14, cx + f * 4, yy - 18 - flap * 12, cx + f * 10, yy + 12)
    col(0.24, 0.38, 0.3)
    g.line(cx - f * 2, yy + 14, cx - f * 18, yy - 14 - flap * 14)
    g.line(cx + f * 2, yy + 13, cx + f * 4, yy - 18 - flap * 12)
  elseif e.kind == "shield" then
    -- Skeleton Shieldbearer: bones, a rusted helm and a kite shield
    col(0.85, 0.83, 0.74)
    bone(g, cx - 3 + run, y + 30, cx - 4 + run, y + h - 1)
    bone(g, cx + 3 - run, y + 30, cx + 4 - run, y + h - 1)
    -- ribcage
    g.rectangle("fill", cx - 1.5, y + 13, 3, 18)
    for k = 0, 3 do
      g.setLineWidth(1.5)
      g.arc("line", "open", cx, y + 16 + k * 4, 6 - k * 0.6, -pi * 0.9, -pi * 0.1)
    end
    g.setLineWidth(1)
    -- skull with helm
    g.circle("fill", cx - f * 1 + sh, y + 7, 6)
    g.setColor(0, 0, 0)
    g.circle("fill", cx + f * 2 + sh, y + 6, 1.6)
    g.setColor(eye)
    g.circle("fill", cx + f * 2 + sh, y + 6, 0.9)
    col(0.45, 0.4, 0.36)
    g.arc("fill", "pie", cx - f * 1 + sh, y + 6, 7.5, pi, 2 * pi)
    g.rectangle("fill", cx - f * 1 - 0.8 + sh, y + 2, 1.6, 8)
    local bash = e.state == "bash" and 4 or 0
    local sx = cx + f * (8 + bash)
    col(0.5, 0.18, 0.18)
    g.polygon("fill", sx - 5, y + 6, sx + 5, y + 6, sx + 5, y + 28, sx, y + 38, sx - 5, y + 28)
    col(0.7, 0.62, 0.4)
    g.setLineWidth(1.5)
    g.polygon("line", sx - 5, y + 6, sx + 5, y + 6, sx + 5, y + 28, sx, y + 38, sx - 5, y + 28)
    g.setLineWidth(1)
    g.line(sx, y + 8, sx, y + 34)
    g.line(sx - 4, y + 16, sx + 4, y + 16)
  elseif e.kind == "sapper" then
    -- Boomcap: a waddling mushroom with a swelling, glowing red cap
    local arm = e.state == "arm"
    local swell = arm and (1 + 0.15 * math.abs(sin(time * 20))) or 1
    col(0.85, 0.8, 0.68)
    g.rectangle("fill", cx - 5, y + 13, 10, 11, 3, 3)
    g.rectangle("fill", cx - 6 + run, y + 22, 4, 4)
    g.rectangle("fill", cx + 2 - run, y + 22, 4, 4)
    g.setColor(0, 0, 0)
    g.circle("fill", cx + f * 2, y + 17, 1.2)
    g.circle("fill", cx + f * 4.5, y + 17, 1.2)
    col(arm and 1 or 0.78, arm and 0.2 or 0.16, 0.14)
    g.arc("fill", "pie", cx, y + 14, 10 * swell, pi, 2 * pi)
    g.ellipse("fill", cx, y + 14, 10 * swell, 2.5)
    g.setColor(0.95, 0.92, 0.85)
    g.circle("fill", cx - 4, y + 8, 2)
    g.circle("fill", cx + 3, y + 6, 1.6)
    g.circle("fill", cx + 6, y + 11, 1.3)
    if arm then
      g.setBlendMode("add")
      g.setColor(0.5, 0.1, 0.02, 0.8)
      g.circle("fill", cx, y + 10, 16 + sin(time * 30) * 2)
      g.setBlendMode("alpha")
    end
  elseif e.kind == "flamer" then
    -- Salamander: an upright fire-lizard with a glowing throat
    legs(g, cx, y + 28, 10, col, run, {0.75, 0.3, 0.12}, {0.5, 0.18, 0.08})
    col(0.75, 0.3, 0.12)
    g.setLineWidth(4)
    g.line(cx - f * 6, y + 28, cx - f * 14, y + 34, cx - f * 18, y + 30 + sin(time * 5) * 2)
    g.setLineWidth(1)
    g.ellipse("fill", cx, y + 21, 8, 11)
    col(1, 0.75, 0.25)
    g.ellipse("fill", cx + f * 2, y + 22, 4, 8)
    col(0.75, 0.3, 0.12)
    g.polygon("fill", cx - 4 + sh, y + 3, cx + f * 14 + sh, y + 8, cx + f * 4 + sh, y + 14, cx - f * 5 + sh, y + 12)
    g.setColor(0.3, 0.1, 0.05)
    for k = 0, 2 do g.polygon("fill", cx - f * (2 + k * 4), y + 4 + k * 3, cx - f * (5 + k * 4), y + 1 + k * 3, cx - f * (6 + k * 4), y + 6 + k * 3) end
    g.setColor(eye)
    g.circle("fill", cx + f * 6 + sh, y + 6, 1.8)
    g.setColor(1, 0.55, 0.15, 0.5 + 0.5 * sin(time * 25))
    g.circle("fill", cx + f * 13, y + 9, 2)
    if e.state == "spray" then
      for i = 1, 14 do
        local k = ((time * 3 + i * 0.071) % 1)
        local fx = cx + f * (16 + k * 140)
        local fy = y + 12 + sin(i * 7 + time * 20) * 9 * k + k * 8
        g.setColor(1, 0.4 + 0.5 * (1 - k), 0.1, 0.85 * (1 - k))
        g.circle("fill", fx, fy, 4 + k * 10)
      end
    end
  end

  if e.frozen then
    -- encased in ice
    g.setColor(0.6, 0.88, 1, 0.45)
    g.rectangle("fill", x - 3, y - 3, w + 6, h + 6, 4, 4)
    g.setColor(0.9, 0.98, 1, 0.9)
    g.setLineWidth(1.5)
    g.rectangle("line", x - 3, y - 3, w + 6, h + 6, 4, 4)
    g.line(x + 2, y + 2, x + 8, y + 10)
    g.line(x + w - 4, y + 4, x + w - 9, y + 12)
    g.setLineWidth(1)
  end
  if e.burn then
    for i = 1, 4 do
      local k = (time * 2 + i * 0.25) % 1
      g.setColor(1, 0.5 + 0.4 * (1 - k), 0.1, 0.8 * (1 - k))
      g.circle("fill", x + (i / 5) * w, y + h * 0.6 - k * 20, 3 + (1 - k) * 2)
    end
  end
  if e.elite then
    g.setColor(D.brass)
    g.polygon("fill", cx - 7, y - 4, cx - 7, y - 11, cx - 3.5, y - 7, cx, y - 12, cx + 3.5, y - 7, cx + 7, y - 11, cx + 7, y - 4)
  end
  if (e.stun or 0) > 0 then
    g.setColor(1, 0.92, 0.5)
    for i = 0, 2 do
      local a = time * 5 + i * 2.1
      local px, py = cx + cos(a) * 12, y - 10 + sin(a) * 4
      g.polygon("fill", px, py - 3, px + 1, py - 1, px + 3, py, px + 1, py + 1, px, py + 3, px - 1, py + 1, px - 3, py, px - 1, py - 1)
    end
  end
  if e.hp and e.maxHp and e.hp < e.maxHp then
    g.setColor(0.05, 0.03, 0.06, 0.75)
    g.rectangle("fill", cx - 16, y - 18, 32, 4)
    g.setColor(D.signal)
    g.rectangle("fill", cx - 16, y - 18, 32 * U.clamp(e.hp / e.maxHp, 0, 1), 4)
  end
end

-- F3 debug: hurtboxes in green, the movement box in faint white
function E.drawBoxes(e)
  local g = love.graphics
  g.setColor(1, 1, 1, 0.25)
  g.rectangle("line", e.x, e.y, e.w, e.h)
  g.setColor(0.2, 1, 0.4, 0.9)
  for _, b in ipairs(E.boxes(e)) do g.rectangle("line", b[1], b[2], b[3], b[4]) end
end

return E
