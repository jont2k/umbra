-- Enemy AI. Every attack has a wind-up with a visible telegraph (e.tele) before it can hurt.
-- AI runs on the host only; clients receive positions + telegraphs in snapshots.
local U = require "src.util"
local D = require "src.data"
local Phys = require "src.physics"

local E = {}
local nextId = 0
function E.resetIds() nextId = 0 end

function E.new(kind, x, y, hpMul)
  local d = D.enemies[kind]
  nextId = nextId + 1
  local hp = math.floor(d.hp * (hpMul or 1))
  local e = {id = nextId, kind = kind, w = d.w, h = d.h, hp = hp, maxHp = hp, vx = 0, vy = 0,
             state = "idle", t = 0, face = -1, stun = 0, flash = 0, cd = 0.4 + love.math.random() * 0.8}
  e.x, e.y = x - d.w / 2, y - d.h
  return e
end

local function gravity(e, dt, game)
  e.vy = math.min(e.vy + 1800 * dt, 900)
  Phys.move(e, game.level, dt)
end

-- turn around at walls and ledges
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
    if e.kind ~= "shade" then gravity(e, dt, game) end
    if e.stun <= 0 then e.state, e.cd = "idle", 0.6 end
    return
  end
  e.t = e.t - dt
  e.cd = e.cd - dt
  E[e.kind](e, dt, game)
end

-- Crawler: patrols, rears up (red lane shows lunge path), then lunges.
function E.crawler(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  if e.state == "idle" or e.state == "patrol" then
    e.state = "patrol"
    patrol(e, 70, L)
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
    game:hurtPlayersInRect(e.x, e.y, e.w, e.h, 16)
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

-- Spitter: tracks you with a laser sight, locks (sight flashes), then fires.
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
      game:spawnEnemyShot(cx, cy, e.aimA, 560, 14, 7)
      e.state, e.cd, e.tele = "idle", 1.4 + love.math.random() * 0.6, nil
    end
  end
  e.vx = 0
  gravity(e, dt, game)
end

-- Shade: floats above you, paints a strike column on the ground, then smites it.
function E.shade(e, dt, game)
  local L = game.level
  local cx, cy = e.x + e.w / 2, e.y + e.h / 2
  e.bob = (e.bob or 0) + dt
  if e.state == "idle" then
    local p = game:nearestPlayer(cx, cy, 700)
    if p then
      local dx, dy = p:cx() - cx, (p:cy() - 180) - cy
      local d = math.sqrt(dx * dx + dy * dy)
      if d > 10 then e.vx, e.vy = dx / d * 130, dy / d * 130 else e.vx, e.vy = 0, 0 end
      e.face = dx > 0 and 1 or -1
      if e.cd <= 0 and math.abs(p:cx() - cx) < 260 then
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
      game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 18)
      game:fxEvent({k = "strike", x = t.x, y = t.y, w = t.w, h = t.h})
      e.state, e.cd, e.tele = "idle", 2.4, nil
    end
  end
  e.x = e.x + e.vx * dt
  e.y = U.clamp(e.y + e.vy * dt, 10, L.H * L.TILE - 160)
end

-- Brute: raises its fists (shockwave zone appears on the ground both sides), then slams.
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
      game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 26)
      game:fxEvent({k = "shake", a = 7})
      game:fxEvent({k = "boom", x = cx, y = e.y + e.h, r = 120})
      e.state, e.t, e.tele = "recover", 1.1, nil
    end
  elseif e.state == "recover" then
    e.vx = 0
    if e.t <= 0 then e.state, e.cd = "patrol", 1.2 end
  end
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
  local face = e.face or 1
  local eyeR = winding and 1 or 0.9
  local eyeG = winding and 0.15 or 0.45

  if e.kind == "crawler" then
    g.setColor(0.12, 0.04, 0.16)
    g.setLineWidth(3)
    for i = 0, 2 do
      local lx = x + 5 + i * 8 + sh
      local k = math.sin(time * 14 + i * 2) * 3
      g.line(lx, y + h - 6, lx - 4 + k, y + h)
    end
    g.setLineWidth(1)
    col(0.32, 0.12, 0.38)
    g.rectangle("fill", x + sh, y + 2, w, h - 6, 8, 8)
    g.setColor(eyeR, eyeG, 0.3)
    g.circle("fill", cx + face * 5 + sh, y + 8, 3)
    g.circle("fill", cx + face * 11 + sh, y + 8, 2.5)
  elseif e.kind == "spitter" then
    col(0.18, 0.28, 0.2)
    g.rectangle("fill", x + 6, y + 14, w - 12, h - 14, 3, 3)
    col(0.3, 0.5, 0.25)
    g.circle("fill", cx + sh, y + 10, 11)
    g.setColor(0.08, 0.02, 0.05)
    g.circle("fill", cx + face * 6 + sh, y + 10, 5)
    g.setColor(eyeR, eyeG, 0.3)
    g.circle("fill", cx - face * 3 + sh, y + 5, 2.5)
  elseif e.kind == "shade" then
    local bob = math.sin(time * 3 + e.id) * 3
    col(0.12, 0.08, 0.25, 0.9)
    g.polygon("fill", cx, y + bob, x + w, y + h + bob, cx + 4, y + h - 6 + bob, cx - 4, y + h + bob - 2, x, y + h + bob)
    g.setColor(0.5, 0.4, 0.9, 0.5)
    g.circle("line", cx, y + 10 + bob, 9)
    g.setColor(eyeR, eyeG + 0.3, 1)
    g.circle("fill", cx - 4, y + 11 + bob, 2.5)
    g.circle("fill", cx + 4, y + 11 + bob, 2.5)
  elseif e.kind == "brute" then
    local raise = e.state == "raise" and -14 or 0
    col(0.3, 0.1, 0.15)
    g.rectangle("fill", x + sh, y + 6, w, h - 6, 6, 6)
    g.setColor(0.2, 0.05, 0.1)
    g.polygon("fill", x + 4, y + 8, x + 10, y - 6, x + 14, y + 8)
    g.polygon("fill", x + w - 4, y + 8, x + w - 10, y - 6, x + w - 14, y + 8)
    col(0.4, 0.15, 0.2)
    g.rectangle("fill", x - 8 + sh, y + 16 + raise, 10, 22, 3, 3)
    g.rectangle("fill", x + w - 2 + sh, y + 16 + raise, 10, 22, 3, 3)
    g.setColor(eyeR, eyeG, 0.2)
    g.rectangle("fill", cx + face * 6 - 4 + sh, y + 14, 8, 4)
  end

  if (e.stun or 0) > 0 then
    g.setColor(1, 0.95, 0.5)
    for i = 0, 2 do
      local a = time * 5 + i * 2.1
      g.circle("fill", cx + math.cos(a) * 12, y - 8 + math.sin(a) * 4, 2.5)
    end
  end
  if e.hp and e.maxHp and e.hp < e.maxHp then
    g.setColor(0, 0, 0, 0.6)
    g.rectangle("fill", cx - 16, y - 14, 32, 4)
    g.setColor(0.9, 0.3, 0.6)
    g.rectangle("fill", cx - 16, y - 14, 32 * U.clamp(e.hp / e.maxHp, 0, 1), 4)
  end
end

return E
