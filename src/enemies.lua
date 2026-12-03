-- Enemy AI. Every attack has a wind-up with a visible telegraph (e.tele) before it can hurt,
-- and every hit can be parried. AI runs on the host only; clients receive snapshots.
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
  return e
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

-- push from a melee hit
function E.knock(e, dir, force)
  if D.enemies[e.kind].heavy then force = force * 0.3 end
  e.kbx = dir * force
  if e.kind ~= "shade" and force > 150 then e.vy = math.min(e.vy, -force * 0.35) end
end

local function patrol(e, speed, L)
  local aheadX = e.face > 0 and (e.x + e.w + 2) or (e.x - 2)
  if e.onGround and (not L:anyAtPixel(aheadX, e.y + e.h + 4) or L:solidAtPixel(aheadX, e.y + e.h - 4)) then
    e.face = -e.face
  end
  e.vx = speed * e.face
end

function E.update(e, dt, game)
  e.flash = math.max(0, e.flash - dt)
  if e.stun > 0 then
    e.stun = e.stun - dt
    e.tele, e.vx = nil, 0
    if e.kind ~= "shade" then gravity(e, dt, game)
    else e.x = e.x + e.kbx * dt; e.kbx = e.kbx * math.max(0, 1 - dt * 9) end
    if e.stun <= 0 then e.state, e.cd = "idle", 0.6 end
    return
  end
  e.t = e.t - dt
  e.cd = e.cd - dt
  E[e.kind](e, dt, game)
end

-- Ombra Hound: prowls, crouches (red lane shows its pounce), then pounces.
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
      e.tele = {k = "rect", x = e.face > 0 and e.x or e.x - len, y = e.y - 6, w = e.w + len, h = e.h + 6, p = 0}
    end
  elseif e.state == "wind" then
    e.vx = 0
    e.tele.p = U.clamp(1 - e.t / 0.6, 0, 1)
    if e.t <= 0 then e.state, e.t, e.tele = "lunge", 0.36, nil end
  elseif e.state == "lunge" then
    e.vx = 560 * e.face
    game:hurtPlayersInRect(e.x, e.y, e.w, e.h, 16, e)
    local aheadX = e.face > 0 and (e.x + e.w + 4) or (e.x - 4)
    if e.t <= 0 or e.wallHit or (e.onGround and not L:anyAtPixel(aheadX, e.y + e.h + 4)) then
      e.state, e.t, e.vx = "recover", 0.7, 0
    end
  elseif e.state == "recover" then
    e.vx = 0
    if e.t <= 0 then e.state, e.cd = "patrol", 1.0 end
  end
  gravity(e, dt, game)
end

-- Plague Doctor: raises a vial while a sight line tracks you, locks (line flashes), then throws.
function E.spitter(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + 8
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
      game:spawnEnemyShot(cx, cy, e.aimA, 520, 14, 7, e.id)
      e.state, e.cd, e.tele = "idle", 1.4 + love.math.random() * 0.6, nil
    end
  end
  e.vx = 0
  gravity(e, dt, game)
end

-- Gargoyle: glides above you, marks a column of falling stone, then drops it.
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
    e.tele = {k = "rect", x = e.markX - 26, y = cy, w = 52, h = math.max(8, gy - cy), p = U.clamp(1 - e.t, 0, 1), lock = e.t <= 0.45}
    if e.t <= 0 then
      local t = e.tele
      game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 18, e)
      game:fxEvent({k = "strike", x = t.x, y = t.y, w = t.w, h = t.h})
      e.state, e.cd, e.tele = "idle", 2.4, nil
    end
  end
  e.x = e.x + (e.vx + e.kbx) * dt
  e.kbx = e.kbx * math.max(0, 1 - dt * 9)
  e.y = U.clamp(e.y + e.vy * dt, 10, L.H * L.TILE - 160)
end

-- Landsknecht: heaves his hammer overhead (shockwave zone appears both sides), then slams.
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

-- Bombardiere: lights a fuse while a blast circle marks where the bomb will land, then lobs it.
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
      local T = 0.85
      local g = 900
      local vx = (e.tx - cx) / T
      local vy = (e.ty - 6 - cy - 0.5 * g * T * T) / T
      local s = {x = cx, y = cy, vx = vx, vy = vy, r = 8, dmg = 20, life = T, isShot = true, g = g, explode = 64, ownerId = e.id, bomb = true}
      game.eshots[#game.eshots + 1] = s
      e.state, e.t = "throw", T
      e.tele.lock = true
    end
  elseif e.state == "throw" then
    -- keep the landing zone visible until the bomb bursts
    e.tele.p = U.clamp(0.6 + (1 - e.t / 0.85) * 0.4, 0, 1)
    if e.t <= 0 then e.state, e.cd, e.tele = "idle", 2.0 + love.math.random(), nil end
  end
  e.vx = 0
  gravity(e, dt, game)
end

----------------------------------------------------------------------------- drawing
function E.draw(e, time)
  local g = love.graphics
  local x, y, w, h = e.x, e.y, e.w, e.h
  local cx = x + w / 2
  local fl = (e.flash or 0) > 0
  local function col(r, gg, b, a) if fl then g.setColor(1, 1, 1, a or 1) else g.setColor(r, gg, b, a or 1) end end
  local winding = e.state == "wind" or e.state == "aim" or e.state == "mark" or e.state == "raise"
  local sh = winding and math.sin(time * 60) * 1.5 or 0
  local f = e.face or 1
  local eye = winding and {1, 0.25, 0.1} or {0.95, 0.55, 0.15}
  if e.elite then
    g.setColor(1, 0.8, 0.3, 0.35 + math.sin(time * 6 + e.id) * 0.15)
    g.ellipse("fill", cx, y + h, w * 0.75, 6)
    eye = {1, 0.85, 0.3}
  end

  if e.kind == "crawler" then
    -- shadow hound
    local run = math.sin(time * 16 + e.id) * 3
    g.setLineWidth(3)
    g.setColor(0.1, 0.07, 0.06)
    g.line(x + 6 + sh, y + 12, x + 4 + run, y + h)
    g.line(x + 11 + sh, y + 12, x + 13 - run, y + h)
    g.line(x + w - 11 + sh, y + 12, x + w - 13 + run, y + h)
    g.line(x + w - 6 + sh, y + 12, x + w - 4 - run, y + h)
    g.line(cx - f * 13 + sh, y + 8, cx - f * 20, y + 2 + math.sin(time * 9) * 3)
    g.setLineWidth(1)
    col(0.16, 0.11, 0.1)
    g.ellipse("fill", cx + sh, y + 10, w / 2 - 2, 6)
    g.circle("fill", cx + f * 13 + sh, y + 6, 6)
    g.polygon("fill", cx + f * 10 + sh, y + 2, cx + f * 12 + sh, y - 6, cx + f * 15 + sh, y + 1)
    col(0.16, 0.11, 0.1)
    g.polygon("fill", cx + f * 17 + sh, y + 5, cx + f * 24 + sh, y + 8, cx + f * 17 + sh, y + 10)
    g.setColor(eye)
    g.circle("fill", cx + f * 15 + sh, y + 5, 1.8)
  elseif e.kind == "spitter" then
    -- plague doctor: robe, wide hat, beaked mask
    col(0.13, 0.1, 0.1)
    g.polygon("fill", cx - 5, y + 12, cx + 5, y + 12, x + w + 2, y + h, x - 2, y + h)
    col(0.88, 0.82, 0.68)
    g.circle("fill", cx + sh, y + 10, 6)
    g.polygon("fill", cx + f * 4 + sh, y + 8, cx + f * 17 + sh, y + 14, cx + f * 4 + sh, y + 14)
    g.setColor(eye)
    g.circle("fill", cx + f * 2 + sh, y + 9, 2)
    col(0.1, 0.08, 0.08)
    g.ellipse("fill", cx + sh, y + 4, 12, 3)
    g.rectangle("fill", cx - 5 + sh, y - 4, 10, 8, 2, 2)
    if e.state == "aim" then
      g.setColor(0.55, 0.85, 0.3, 0.9)
      g.circle("fill", cx - f * 9, y + 6, 4)
    end
  elseif e.kind == "shade" then
    -- gargoyle
    local bob = math.sin(time * 3 + e.id) * 3
    local flap = math.sin(time * 10 + e.id) * 8
    col(0.42, 0.4, 0.4)
    g.polygon("fill", cx - 4, y + 10 + bob, x - 12, y + 2 + bob + flap, x - 6, y + 18 + bob)
    g.polygon("fill", cx + 4, y + 10 + bob, x + w + 12, y + 2 + bob + flap, x + w + 6, y + 18 + bob)
    col(0.52, 0.5, 0.48)
    g.ellipse("fill", cx, y + 16 + bob, 9, 11)
    g.circle("fill", cx, y + 6 + bob, 7)
    g.polygon("fill", cx - 6, y + 2 + bob, cx - 8, y - 6 + bob, cx - 2, y + 1 + bob)
    g.polygon("fill", cx + 6, y + 2 + bob, cx + 8, y - 6 + bob, cx + 2, y + 1 + bob)
    g.setColor(eye)
    g.circle("fill", cx - 3, y + 6 + bob, 1.8)
    g.circle("fill", cx + 3, y + 6 + bob, 1.8)
  elseif e.kind == "brute" then
    -- landsknecht in slashed stripes and a morion helmet
    local raise = e.state == "raise"
    for i = 0, 3 do
      if i % 2 == 0 then col(0.55, 0.12, 0.12) else col(0.8, 0.62, 0.2) end
      g.rectangle("fill", x + 4 + i * 7.5 + sh, y + 14, 7.5, 18)
    end
    col(0.42, 0.43, 0.48)
    g.rectangle("fill", x + 7 + sh, y + 14, w - 14, 12, 3, 3)
    col(0.2, 0.15, 0.12)
    g.rectangle("fill", x + 8, y + 32, 8, h - 32)
    g.rectangle("fill", x + w - 16, y + 32, 8, h - 32)
    col(0.85, 0.72, 0.58)
    g.circle("fill", cx + sh, y + 9, 6)
    col(0.5, 0.5, 0.55)
    g.arc("fill", "pie", cx + sh, y + 6, 11, math.pi, 2 * math.pi)
    g.polygon("fill", cx - 15 + sh, y + 6, cx + 15 + sh, y + 6, cx + sh, y - 9)
    g.setColor(eye)
    g.rectangle("fill", cx + f * 2 - 2 + sh, y + 8, 4, 2)
    -- hammer
    local hx, hy = cx + f * 14, y + 22
    local ang = raise and (-math.pi / 2 - f * 0.4) or (f > 0 and 0.4 or math.pi - 0.4)
    local ex, ey = hx + math.cos(ang) * 30, hy + math.sin(ang) * 30
    g.setLineWidth(4)
    g.setColor(0.4, 0.26, 0.14)
    g.line(hx, hy, ex, ey)
    g.setLineWidth(1)
    col(0.35, 0.35, 0.4)
    g.circle("fill", ex, ey, 8)
  elseif e.kind == "bomber" then
    -- grenadier: buff coat, morion, round bomb
    col(0.35, 0.27, 0.18)
    g.rectangle("fill", x + 3, y + 12, w - 6, h - 20, 4, 4)
    col(0.22, 0.16, 0.12)
    g.rectangle("fill", x + 5, y + h - 8, 5, 8)
    g.rectangle("fill", x + w - 10, y + h - 8, 5, 8)
    col(0.85, 0.72, 0.58)
    g.circle("fill", cx + sh, y + 8, 6)
    col(0.5, 0.5, 0.55)
    g.arc("fill", "pie", cx + sh, y + 5, 9, math.pi, 2 * math.pi)
    g.setColor(eye)
    g.rectangle("fill", cx + f * 2 - 2 + sh, y + 7, 4, 2)
    if e.state == "aim" then
      local bx, by = cx - f * 10, y + 2
      g.setColor(0.08, 0.07, 0.07)
      g.circle("fill", bx, by, 7)
      g.setColor(1, 0.8, 0.3)
      g.circle("fill", bx + 3, by - 7, 2 + math.sin(time * 40))
    end
  end
  if e.elite then
    g.setColor(1, 0.82, 0.3)
    g.polygon("fill", cx - 6, y - 6, cx - 6, y - 12, cx - 3, y - 9, cx, y - 13, cx + 3, y - 9, cx + 6, y - 12, cx + 6, y - 6)
  end

  if (e.stun or 0) > 0 then
    g.setColor(1, 0.85, 0.35)
    for i = 0, 2 do
      local a = time * 5 + i * 2.1
      g.circle("fill", cx + math.cos(a) * 12, y - 10 + math.sin(a) * 4, 2.5)
    end
  end
  if e.hp and e.maxHp and e.hp < e.maxHp then
    g.setColor(0.15, 0.1, 0.06, 0.7)
    g.rectangle("fill", cx - 16, y - 16, 32, 4)
    g.setColor(D.crimson)
    g.rectangle("fill", cx - 16, y - 16, 32 * U.clamp(e.hp / e.maxHp, 0, 1), 4)
  end
end

return E
