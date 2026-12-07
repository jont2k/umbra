-- Rendering for the world and HUD, in a storybook high-fantasy style: painted dusk skies, moonlit
-- ruins, candlelit crypts, glowing runes and gold filigree. Extends the Game table from game.lua.
local U = require "src.util"
local D = require "src.data"
local E = require "src.enemies"
local Player = require "src.player"

return function(Game)
local SW, SH = 1280, 720
local PAPER, OIL, BRASS, SIGNAL = D.paper, D.oil, D.brass, D.signal
local floor, sin, cos, pi = math.floor, math.sin, math.cos, math.pi

------------------------------------------------------------------------------ UI pieces
-- Night-blue vellum panel with a gold filigree border and little diamond studs at the corners.
local function panel(x, y, w, h, alpha)
  local g = love.graphics
  local a = alpha or 1
  g.setColor(0, 0, 0, 0.45 * a)
  g.rectangle("fill", x + 3, y + 4, w, h, 6, 6)
  g.setColor(0.09, 0.09, 0.16, 0.95 * a)
  g.rectangle("fill", x, y, w, h, 6, 6)
  g.setColor(0.16, 0.15, 0.27, 0.9 * a)
  g.rectangle("fill", x + 2, y + 2, w - 4, math.min(h - 4, 10), 5, 5)
  g.setLineWidth(1.5)
  g.setColor(BRASS[1], BRASS[2], BRASS[3], 0.85 * a)
  g.rectangle("line", x + 3.5, y + 3.5, w - 7, h - 7, 4, 4)
  g.setLineWidth(1)
  g.setColor(BRASS[1], BRASS[2], BRASS[3], 0.35 * a)
  g.rectangle("line", x + 7, y + 7, w - 14, h - 14, 2, 2)
  g.setColor(0.02, 0.02, 0.05, a)
  g.rectangle("line", x, y, w, h, 6, 6)
  g.setColor(1, 0.86, 0.5, a)
  for _, c in ipairs({{x + 3.5, y + 3.5}, {x + w - 3.5, y + 3.5}, {x + 3.5, y + h - 3.5}, {x + w - 3.5, y + h - 3.5}}) do
    g.polygon("fill", c[1], c[2] - 3.5, c[1] + 3.5, c[2], c[1], c[2] + 3.5, c[1] - 3.5, c[2])
  end
  if w > 80 then
    g.setColor(BRASS[1], BRASS[2], BRASS[3], 0.9 * a)
    local mx = x + w / 2
    g.polygon("fill", mx - 5, y + 3.5, mx, y - 1.5, mx + 5, y + 3.5, mx, y + 8.5)
  end
end
Game.panel = panel

-- runic warding band (gold glyphs on dark stone) in a rectangle
local function hazard(g, x, y, w, h, a)
  g.setColor(0.12, 0.1, 0.18, a or 1)
  g.rectangle("fill", x, y, w, h)
  g.setColor(0.95, 0.75, 0.3, (a or 1) * 0.9)
  g.setLineWidth(1.5)
  for sx = x + 4, x + w - 8, 12 do
    local k = floor(sx * 0.37) % 4
    local cy = y + h / 2
    if k == 0 then g.line(sx, cy - h * 0.3, sx + 6, cy + h * 0.3); g.line(sx + 6, cy - h * 0.3, sx, cy + h * 0.3)
    elseif k == 1 then g.line(sx + 3, cy - h * 0.32, sx + 3, cy + h * 0.32); g.line(sx + 3, cy - h * 0.1, sx + 7, cy - h * 0.32)
    elseif k == 2 then g.polygon("line", sx + 3, cy - h * 0.3, sx + 7, cy, sx + 3, cy + h * 0.3, sx - 1, cy)
    else g.line(sx, cy + h * 0.3, sx + 3, cy - h * 0.3, sx + 6, cy + h * 0.3) end
  end
  g.setLineWidth(1)
end
Game.hazard = hazard

local function drawTele(t, time)
  local g = love.graphics
  if t.k == "multi" then
    for _, s in ipairs(t.list or {}) do drawTele(s, time) end
    return
  end
  local p = t.p or 0
  if t.k == "line" then
    if t.on then
      g.setColor(0.85, 0.12, 0.08, 0.85)
      g.setLineWidth(t.w or 8)
      g.line(t.x1, t.y1, t.x2, t.y2)
      g.setColor(1, 0.9, 0.6, 0.95)
      g.setLineWidth((t.w or 8) * 0.35)
      g.line(t.x1, t.y1, t.x2, t.y2)
    else
      local a = 0.3 + 0.5 * p
      if t.lock then a = 0.55 + 0.45 * math.abs(sin(time * 30)) end
      g.setColor(1, 0.1, 0.08, a)
      g.setLineWidth(1.5 + p * 2 + (t.w or 0) * 0.12 * p)
      g.line(t.x1, t.y1, t.x2, t.y2)
    end
  elseif t.k == "rect" then
    if t.on then
      g.setColor(0.9, 0.3, 0.06, 0.5)
      g.rectangle("fill", t.x, t.y, t.w, t.h)
      g.setColor(1, 0.75, 0.2, 0.7)
      for sx = t.x + 6, t.x + t.w - 6, 16 do
        g.polygon("fill", sx - 6, t.y + t.h, sx, t.y + 4 + sin(time * 30 + sx) * 3, sx + 6, t.y + t.h)
      end
    else
      local blink = t.lock and floor(time * 20) % 2 == 0
      g.setColor(0.9, 0.08, 0.06, 0.18 + 0.15 * p)
      g.rectangle("fill", t.x, t.y, t.w, t.h)
      g.setColor(0.9, 0.1, 0.08, 0.35 * p)
      g.rectangle("fill", t.x, t.y + t.h * (1 - p), t.w, t.h * p)
      g.setColor(1, 0.12, 0.08, blink and 1 or (0.65 + 0.3 * p))
      g.setLineWidth(3)
      g.rectangle("line", t.x, t.y, t.w, t.h)
      g.setLineWidth(2)
      for sx = t.x + 4, t.x + t.w - 8, 14 do g.line(sx, t.y + t.h - 2, sx + 6, t.y + t.h - 8) end
    end
  elseif t.k == "circle" then
    -- a summoning circle: ring, inner ring that fills, and four runes
    g.setColor(0.9, 0.08, 0.06, 0.15 + 0.25 * p)
    g.circle("fill", t.x, t.y, t.r)
    g.setColor(1, 0.12, 0.08, t.lock and (0.6 + 0.4 * math.abs(sin(time * 25))) or 0.9)
    g.setLineWidth(2)
    g.circle("line", t.x, t.y, math.max(1, t.r * p))
    g.circle("line", t.x, t.y, t.r)
    for k = 0, 3 do
      local a = time * 1.5 + k * pi / 2
      local rx, ry = t.x + cos(a) * t.r * 0.78, t.y + sin(a) * t.r * 0.78
      g.polygon("line", rx, ry - 4, rx + 3, ry, rx, ry + 4, rx - 3, ry)
    end
  end
  g.setLineWidth(1)
end
Game.drawTele = drawTele

local function skyGradient(g, sky)
  for i = 0, 71 do
    local t = i / 71
    local a, b, k
    if t < 0.55 then a, b, k = sky[1], sky[2], t / 0.55 else a, b, k = sky[2], sky[3], (t - 0.55) / 0.45 end
    g.setColor(U.lerp(a[1], b[1], k), U.lerp(a[2], b[2], k), U.lerp(a[3], b[3], k))
    g.rectangle("fill", 0, i * 10, SW, 11)
  end
end

-- a scattering of twinkling stars, fixed to a seed
local function stars(g, t, n, maxY, a)
  for i = 1, n do
    local x = (i * 977) % SW
    local y = (i * 571) % maxY
    local tw = 0.5 + 0.5 * sin(t * (1 + i % 3) + i)
    g.setColor(1, 0.97, 0.9, (0.25 + 0.6 * tw) * (a or 1))
    local r = (i % 7 == 0) and 1.6 or 1
    g.circle("fill", x, y, r)
  end
end

------------------------------------------------------------------------------ skyline pieces
-- Warm lit windows: a hashed grid so the same building always shows the same lights.
local function windows(g, x, y, w, h, seed, far, step, arch)
  step = step or 14
  for wy = y + 10, y + h - 12, step do
    for wx = x + 6, x + w - 9, step - 2 do
      local hsh = (floor(wx * 0.37) * 73 + floor(wy * 0.51) * 151 + seed * 17) % 11
      if hsh < 3 then
        g.setColor(1, 0.74, 0.32, far and 0.35 or 0.8)
        g.rectangle("fill", wx, wy, 4, 6)
        if arch then g.arc("fill", "pie", wx + 2, wy, 2, pi, 2 * pi) end
      end
    end
  end
end

local function smokePlume(g, x, y, t, scale, a, col)
  col = col or {0.3, 0.28, 0.3}
  for i = 1, 6 do
    local k = ((t * 0.12 + i / 6) % 1)
    g.setColor(col[1], col[2], col[3], (1 - k) * 0.35 * a)
    g.circle("fill", x + k * 60 * scale + sin(t + i) * 4, y - k * 120 * scale, (5 + k * 20) * scale)
  end
end

-- a castle-style crenellated top on a rectangle
local function crenels(g, x, y, w, n)
  local cw = w / (n * 2 - 1)
  for k = 0, n - 1 do g.rectangle("fill", x + k * cw * 2, y - cw * 0.9, cw, cw * 0.9 + 1) end
end

-- a pointed cone roof
local function cone(g, cx, y, w, h)
  g.polygon("fill", cx - w / 2, y, cx, y - h, cx + w / 2, y)
end

local function pennant(g, x, y, t, seed, col)
  g.setLineWidth(1.5)
  g.line(x, y, x, y - 22)
  g.setLineWidth(1)
  local wv = sin(t * 4 + seed) * 3
  g.setColor(col)
  g.polygon("fill", x, y - 22, x + 18, y - 18 + wv, x, y - 13)
end

-- a leafy crown made of overlapping circles
local function canopy(g, cx, cy, r, seed)
  for k = 0, 6 do
    local a = k / 7 * pi * 2 + seed
    g.circle("fill", cx + cos(a) * r * 0.55, cy + sin(a) * r * 0.35, r * (0.5 + ((seed * (k + 3)) % 5) * 0.05))
  end
  g.circle("fill", cx, cy, r * 0.6)
end

function Game:drawSkyline()
  local g = love.graphics
  local L = self.level
  local biome = L.biome
  local t = self.time
  for _, d in ipairs(L.decor) do
    local x = d.x - self.cam.x * d.p
    if x > -d.w - 80 and x < SW + 80 then
      local far = d.p < 0.3
      local c = far and {0.36, 0.3, 0.42} or {0.15, 0.12, 0.2}
      if biome == "rovine" then c = far and {0.17, 0.22, 0.34} or {0.07, 0.09, 0.16} end
      if biome == "monastero" then c = far and {0.42, 0.47, 0.6} or {0.18, 0.21, 0.3} end
      if biome == "porto" then c = far and {0.45, 0.55, 0.68} or {0.2, 0.22, 0.3} end
      if biome == "cantiere" then c = far and {0.3, 0.13, 0.1} or {0.11, 0.06, 0.06} end
      if biome == "laguna" then c = far and {0.2, 0.28, 0.24} or {0.07, 0.1, 0.09} end
      local base = SH - (far and 60 or 0)
      if biome == "laguna" or biome == "porto" then base = SH - (far and 120 or 90) end
      local w, h, sd = d.w, d.h, d.seed
      local lit = d.lit and not far
      g.setColor(c)
      local k = d.kind
      if k == "keep" then
        -- castle keep: square tower, crenellations, corner turrets with cone roofs, a banner
        local tw = w * 0.22
        g.rectangle("fill", x + tw * 0.5, base - h * 0.75, w - tw, h * 0.75)
        crenels(g, x + tw * 0.5, base - h * 0.75, w - tw, 5)
        g.rectangle("fill", x, base - h * 0.88, tw, h * 0.88)
        g.rectangle("fill", x + w - tw, base - h * 0.88, tw, h * 0.88)
        cone(g, x + tw / 2, base - h * 0.88, tw * 1.3, h * 0.2)
        cone(g, x + w - tw / 2, base - h * 0.88, tw * 1.3, h * 0.2)
        g.rectangle("fill", x + w * 0.4, base - h * 0.95, w * 0.2, h * 0.25)
        cone(g, x + w * 0.5, base - h * 0.95, w * 0.28, h * 0.12)
        g.setColor(c)
        pennant(g, x + w * 0.5, base - h * 1.07, t, sd, far and {0.5, 0.2, 0.25} or {0.75, 0.12, 0.14})
        if lit then windows(g, x + tw * 0.5, base - h * 0.7, w - tw, h * 0.6, sd, far, 22, true) end
      elseif k == "cottage" then
        -- timber cottage with a steep thatched roof and a smoking chimney
        g.rectangle("fill", x, base - h * 0.55, w, h * 0.55)
        g.polygon("fill", x - 8, base - h * 0.55, x + w * 0.5, base - h, x + w + 8, base - h * 0.55)
        g.rectangle("fill", x + w * 0.7, base - h * 0.95, 9, h * 0.3)
        smokePlume(g, x + w * 0.7 + 4, base - h * 0.95, t + sd, far and 0.5 or 0.7, far and 0.5 or 0.8)
        g.setColor(c[1] * 1.6, c[2] * 1.5, c[3] * 1.3)
        g.setLineWidth(2)
        g.line(x + 2, base - h * 0.3, x + w - 2, base - h * 0.3)
        g.line(x + w * 0.33, base - h * 0.55, x + w * 0.33, base)
        g.line(x + w * 0.66, base - h * 0.55, x + w * 0.66, base)
        g.setLineWidth(1)
        if lit then
          g.setColor(1, 0.72, 0.3, 0.85)
          g.rectangle("fill", x + w * 0.12, base - h * 0.48, 9, 9)
          g.rectangle("fill", x + w * 0.76, base - h * 0.48, 9, 9)
        end
      elseif k == "windmill" then
        g.polygon("fill", x, base, x + w * 0.2, base - h * 0.7, x + w * 0.8, base - h * 0.7, x + w, base)
        cone(g, x + w / 2, base - h * 0.7, w * 0.8, h * 0.16)
        local hx, hy = x + w / 2, base - h * 0.72
        local a0 = t * 0.6 + sd
        g.setLineWidth(far and 2 or 3)
        for s = 0, 3 do
          local a = a0 + s * pi / 2
          local ex, ey = hx + cos(a) * h * 0.42, hy + sin(a) * h * 0.42
          g.line(hx, hy, ex, ey)
          local px, py = -sin(a) * 9, cos(a) * 9
          g.polygon("fill", hx + cos(a) * h * 0.12, hy + sin(a) * h * 0.12, ex, ey, ex + px, ey + py, hx + cos(a) * h * 0.12 + px, hy + sin(a) * h * 0.12 + py)
        end
        g.setLineWidth(1)
      elseif k == "oak" then
        g.polygon("fill", x + w * 0.44, base, x + w * 0.47, base - h * 0.5, x + w * 0.53, base - h * 0.5, x + w * 0.56, base)
        canopy(g, x + w / 2, base - h * 0.62, w * 0.5, sd % 7)
      elseif k == "wizardtower" then
        g.polygon("fill", x, base, x + w * 0.12, base - h * 0.78, x + w * 0.88, base - h * 0.78, x + w, base)
        g.rectangle("fill", x - 4, base - h * 0.8, w + 8, 6)
        local lean = sin(sd) * 8
        g.polygon("fill", x - 6, base - h * 0.8, x + w / 2 + lean, base - h, x + w + 6, base - h * 0.8)
        g.setColor(0.6, 0.45, 1, 0.5 + 0.4 * sin(t * 2 + sd))
        g.circle("fill", x + w / 2 + lean, base - h - 4, 2.5)
        if lit then
          g.setColor(0.65, 0.5, 1, 0.8)
          g.rectangle("fill", x + w * 0.42, base - h * 0.6, 5, 8)
          g.rectangle("fill", x + w * 0.42, base - h * 0.35, 5, 8)
        end
      elseif k == "ruinarch" then
        -- moonlit elven arcade: slender pillars, pointed arches, some broken
        local n = 3
        local cw = w / n
        for i = 0, n - 1 do
          local broken = ((sd + i * 7) % 5) == 0
          local px = x + i * cw
          local ph = broken and h * (0.4 + ((sd * (i + 2)) % 4) * 0.1) or h * 0.78
          g.rectangle("fill", px, base - ph, 7, ph)
          if not broken and i < n - 1 then
            g.setLineWidth(far and 3 or 5)
            local ax, ay = px + cw / 2 + 3, base - h * 0.78
            g.line(px + 3, ay, ax, base - h, px + cw + 3, ay)
            g.setLineWidth(1)
          end
        end
        g.rectangle("fill", x + w - 3, base - h * 0.6, 7, h * 0.6)
        g.setColor(c[1] * 1.5, c[2] * 1.6, c[3] * 1.4, 0.9)
        for i = 0, 3 do
          g.circle("fill", x + (sd * (i + 1) * 13) % w, base - (sd * (i + 3) * 7) % (h * 0.7), 2.5 + (i % 2) * 2)
        end
      elseif k == "elftree" then
        -- a towering silver-barked tree with lantern motes
        g.polygon("fill", x + w * 0.38, base, x + w * 0.46, base - h * 0.6, x + w * 0.54, base - h * 0.6, x + w * 0.62, base)
        g.setLineWidth(far and 3 or 5)
        g.line(x + w * 0.5, base - h * 0.55, x + w * 0.22, base - h * 0.75)
        g.line(x + w * 0.5, base - h * 0.6, x + w * 0.8, base - h * 0.78)
        g.setLineWidth(1)
        canopy(g, x + w * 0.5, base - h * 0.82, w * 0.45, sd % 5)
        for i = 0, 4 do
          local bob = sin(t * 1.5 + i + sd) * 4
          g.setColor(0.55, 0.95, 0.85, far and 0.4 or 0.85)
          g.circle("fill", x + w * (0.15 + i * 0.18), base - h * (0.6 + (i % 2) * 0.12) + bob, 2.2)
        end
      elseif k == "spire" then
        g.polygon("fill", x, base, x + w * 0.3, base - h * 0.85, x + w * 0.5, base - h, x + w * 0.7, base - h * 0.85, x + w, base)
        g.setColor(0.55, 0.95, 0.85, 0.5 + 0.4 * sin(t * 1.2 + sd))
        g.circle("fill", x + w * 0.5, base - h * 0.55, far and 2 or 3.5)
      elseif k == "brokentower" then
        local pts = {x, base, x, base - h * 0.8}
        for i = 1, 4 do
          pts[#pts + 1], pts[#pts + 2] = x + w * i / 4, base - h * (0.65 + ((sd * i * 37) % 10) / 30)
        end
        pts[#pts + 1], pts[#pts + 2] = x + w, base
        g.polygon("fill", pts)
        if lit then windows(g, x, base - h * 0.6, w, h * 0.5, sd, far, 24, true) end
      elseif k == "forgestack" then
        -- a carved stone chimney belching embers
        g.polygon("fill", x, base, x + w * 0.15, base - h, x + w * 0.85, base - h, x + w, base)
        g.rectangle("fill", x + w * 0.05, base - h - 8, w * 0.9, 10)
        g.setColor(1, 0.45, 0.1, 0.6)
        g.rectangle("fill", x + w * 0.2, base - h * 0.4, w * 0.6, 6)
        smokePlume(g, x + w * 0.5, base - h - 8, t + sd, far and 0.7 or 1, far and 0.6 or 0.9, {0.18, 0.1, 0.1})
        for i = 1, 4 do
          local kk = (t * 0.5 + i / 4 + sd * 0.01) % 1
          g.setColor(1, 0.6, 0.2, 1 - kk)
          g.circle("fill", x + w * 0.5 + sin(t * 2 + i) * 14 * kk, base - h - 10 - kk * 90, 1.6)
        end
      elseif k == "statue" then
        -- a dwarven king carved into the rock, hands on a great hammer
        g.rectangle("fill", x, base - h * 0.12, w, h * 0.12)
        g.polygon("fill", x + w * 0.15, base - h * 0.12, x + w * 0.25, base - h * 0.75, x + w * 0.75, base - h * 0.75, x + w * 0.85, base - h * 0.12)
        g.rectangle("fill", x + w * 0.33, base - h * 0.92, w * 0.34, h * 0.18, 6, 6)
        g.polygon("fill", x + w * 0.3, base - h * 0.78, x + w * 0.5, base - h * 0.5, x + w * 0.7, base - h * 0.78)
        g.polygon("fill", x + w * 0.3, base - h * 0.9, x + w * 0.5, base - h * 1.02, x + w * 0.7, base - h * 0.9)
        g.rectangle("fill", x + w * 0.47, base - h * 0.6, w * 0.06, h * 0.48)
        g.rectangle("fill", x + w * 0.32, base - h * 0.62, w * 0.36, h * 0.1)
        g.setColor(1, 0.5, 0.15, 0.7 + 0.3 * sin(t * 2 + sd))
        g.circle("fill", x + w * 0.43, base - h * 0.84, 2)
        g.circle("fill", x + w * 0.57, base - h * 0.84, 2)
      elseif k == "hall" then
        -- a dwarven hall front: stepped stone, a great glowing door
        g.rectangle("fill", x, base - h * 0.6, w, h * 0.6)
        g.rectangle("fill", x + w * 0.1, base - h * 0.8, w * 0.8, h * 0.2)
        g.rectangle("fill", x + w * 0.25, base - h, w * 0.5, h * 0.2)
        g.setColor(1, 0.45, 0.12, 0.85)
        g.rectangle("fill", x + w * 0.4, base - h * 0.38, w * 0.2, h * 0.38)
        g.arc("fill", "pie", x + w * 0.5, base - h * 0.38, w * 0.1, pi, 2 * pi)
        if lit then
          g.setColor(1, 0.6, 0.2, 0.8)
          for i = 0, 3 do g.rectangle("fill", x + w * (0.12 + i * 0.22), base - h * 0.52, 5, 10) end
        end
      elseif k == "crucible" then
        g.polygon("fill", x, base - h * 0.7, x + w, base - h * 0.7, x + w * 0.82, base, x + w * 0.18, base)
        g.setColor(1, 0.55, 0.12, 0.9)
        g.ellipse("fill", x + w / 2, base - h * 0.7, w * 0.46, 6)
        g.setColor(1, 0.85, 0.4, 0.6 + 0.3 * sin(t * 3 + sd))
        g.ellipse("fill", x + w / 2, base - h * 0.7, w * 0.25, 3)
      elseif k == "dwarfgate" then
        g.rectangle("fill", x, base - h, w * 0.25, h)
        g.rectangle("fill", x + w * 0.75, base - h, w * 0.25, h)
        g.rectangle("fill", x - 8, base - h - 14, w + 16, 18)
        g.polygon("fill", x + w * 0.25, base - h, x + w * 0.5, base - h * 0.72, x + w * 0.75, base - h)
        g.setColor(1, 0.55, 0.2, 0.7)
        for i = 0, 2 do g.polygon("fill", x + w * (0.3 + i * 0.2), base - h - 8, x + w * (0.33 + i * 0.2), base - h - 2, x + w * (0.3 + i * 0.2), base - h + 4, x + w * (0.27 + i * 0.2), base - h - 2) end
      elseif k == "lavafall" then
        g.rectangle("fill", x - 10, base - h, w + 20, 14)
        for i = 0, 5 do
          local yy = base - h + 14 + ((t * 60 + i * 50 + sd) % (h - 14))
          g.setColor(1, 0.4 + 0.1 * (i % 2), 0.08, 0.85)
          g.rectangle("fill", x + 4, base - h + 14, w - 8, h - 14)
          g.setColor(1, 0.85, 0.35, 0.8)
          g.rectangle("fill", x + 6 + (i * 7) % (w - 14), yy, 3, 16)
        end
        g.setBlendMode("add")
        g.setColor(0.3, 0.1, 0.02)
        g.circle("fill", x + w / 2, base - 10, 60)
        g.setBlendMode("alpha")
      elseif k == "peak" then
        g.setColor(far and {0.44, 0.48, 0.62} or {0.26, 0.29, 0.4})
        g.polygon("fill", x, base, x + w * 0.45, base - h, x + w, base)
        g.setColor(0.92, 0.94, 0.99, far and 0.8 or 1)
        g.polygon("fill", x + w * 0.45, base - h, x + w * 0.33, base - h * 0.72, x + w * 0.4, base - h * 0.76,
                  x + w * 0.47, base - h * 0.68, x + w * 0.56, base - h * 0.75)
      elseif k == "watertower" or k == "watchtower" then
        g.polygon("fill", x, base, x + w * 0.1, base - h * 0.82, x + w * 0.9, base - h * 0.82, x + w, base)
        g.rectangle("fill", x - 6, base - h * 0.86, w + 12, h * 0.06)
        crenels(g, x - 6, base - h * 0.86, w + 12, 4)
        local fl = sin(t * 9 + sd) * 3
        g.setColor(1, 0.55, 0.15, 0.9)
        g.ellipse("fill", x + w / 2, base - h * 0.95, 6 + fl * 0.3, 12 + fl)
        g.setColor(1, 0.9, 0.5, 0.9)
        g.ellipse("fill", x + w / 2, base - h * 0.93, 3, 6)
        g.setBlendMode("add")
        g.setColor(0.2, 0.09, 0.02)
        g.circle("fill", x + w / 2, base - h * 0.95, 40)
        g.setBlendMode("alpha")
      elseif k == "pine" then
        g.setColor(far and {0.24, 0.32, 0.36} or {0.07, 0.13, 0.14})
        g.polygon("fill", x + w / 2, base - h, x, base - h * 0.3, x + w, base - h * 0.3)
        g.polygon("fill", x + w / 2, base - h * 0.7, x - 4, base, x + w + 4, base)
        g.setColor(0.92, 0.94, 0.99, 0.7)
        g.polygon("fill", x + w / 2, base - h, x + w * 0.35, base - h * 0.75, x + w * 0.65, base - h * 0.75)
      elseif k == "lodge" then
        g.rectangle("fill", x, base - h * 0.55, w, h * 0.55)
        g.polygon("fill", x - 10, base - h * 0.55, x + w / 2, base - h, x + w + 10, base - h * 0.55)
        g.setColor(0.92, 0.94, 0.99, 0.8)
        g.polygon("fill", x - 10, base - h * 0.55, x + w / 2, base - h, x + w + 10, base - h * 0.55, x + w / 2, base - h * 0.88)
        if lit then
          g.setColor(1, 0.72, 0.3, 0.85)
          g.rectangle("fill", x + w * 0.45, base - h * 0.4, 8, 10)
        end
      elseif k == "deadtree" then
        g.setLineWidth(far and 3 or 5)
        local tx = x + w / 2
        g.line(tx, base, tx + sin(sd) * 6, base - h * 0.6)
        g.setLineWidth(far and 2 or 3)
        for i = 0, 4 do
          local by = base - h * (0.35 + i * 0.12)
          local dir = (i % 2 == 0) and 1 or -1
          local ex, ey = tx + dir * w * (0.3 + (i % 3) * 0.08), by - h * 0.18
          g.line(tx, by, ex, ey)
          g.line(ex, ey, ex + dir * 10, ey - 12)
          g.line(ex, ey, ex + dir * 14, ey + 4)
        end
        g.setLineWidth(1)
      elseif k == "willow" then
        g.polygon("fill", x + w * 0.45, base, x + w * 0.48, base - h * 0.55, x + w * 0.52, base - h * 0.55, x + w * 0.55, base)
        canopy(g, x + w / 2, base - h * 0.68, w * 0.4, sd % 3)
        g.setLineWidth(2)
        for i = 0, 9 do
          local sx = x + w * (0.1 + i * 0.09)
          g.line(sx, base - h * 0.62, sx + sin(t * 0.8 + i) * 4, base - h * 0.2)
        end
        g.setLineWidth(1)
      elseif k == "stilthut" then
        g.setLineWidth(3)
        for i = 0, 3 do g.line(x + 6 + i * (w - 12) / 3, base, x + 6 + i * (w - 12) / 3, base - h * 0.45) end
        g.setLineWidth(1)
        g.rectangle("fill", x - 4, base - h * 0.48, w + 8, 6)
        g.rectangle("fill", x + 6, base - h * 0.78, w - 12, h * 0.32)
        g.polygon("fill", x - 2, base - h * 0.78, x + w * 0.55, base - h, x + w + 2, base - h * 0.78)
        if lit then
          g.setColor(0.55, 1, 0.5, 0.75)
          g.rectangle("fill", x + w * 0.4, base - h * 0.7, 8, 9)
        end
      elseif k == "witchtower" then
        local bend = sin(sd) * 14
        g.polygon("fill", x, base, x + w * 0.15 + bend * 0.4, base - h * 0.75, x + w * 0.85 + bend * 0.4, base - h * 0.75, x + w, base)
        g.polygon("fill", x - 6 + bend * 0.4, base - h * 0.75, x + w / 2 + bend, base - h, x + w + 6 + bend * 0.4, base - h * 0.75)
        g.setColor(0.55, 1, 0.5, 0.6 + 0.3 * sin(t * 3 + sd))
        g.rectangle("fill", x + w * 0.42 + bend * 0.3, base - h * 0.55, 6, 8)
      elseif k == "galleon" then
        -- a corsair galleon: curved hull, three masts, square sails, a jolly flag
        local hy = base - 18
        g.polygon("fill", x, hy - 34, x + w * 0.12, hy - 26, x + w * 0.88, hy - 26, x + w, hy - 44, x + w * 0.9, hy + 10, x + w * 0.1, hy + 10)
        g.rectangle("fill", x + w * 0.02, hy - 52, w * 0.16, 20)
        for i, mx in ipairs({0.3, 0.52, 0.74}) do
          local mh = h * (i == 2 and 1 or 0.82)
          g.setLineWidth(far and 2 or 3)
          g.line(x + w * mx, hy - 26, x + w * mx, hy - mh)
          g.setLineWidth(1)
          local sw = w * 0.17
          local billow = sin(t * 1.5 + sd + i) * 3
          g.setColor(far and {c[1] * 1.35, c[2] * 1.3, c[3] * 1.2} or {0.7, 0.66, 0.58})
          for s = 0, 1 do
            local sy = hy - mh + 10 + s * mh * 0.38
            g.polygon("fill", x + w * mx - sw / 2, sy, x + w * mx + sw / 2, sy, x + w * mx + sw / 2 + billow, sy + mh * 0.3, x + w * mx - sw / 2 + billow, sy + mh * 0.3)
          end
          g.setColor(c)
        end
        g.setColor(0.1, 0.08, 0.1)
        local fx, fy = x + w * 0.52, hy - h
        g.polygon("fill", fx, fy, fx + 18, fy + 2 + sin(t * 4 + sd) * 2, fx + 18, fy + 12, fx, fy + 10)
        if lit then
          g.setColor(1, 0.75, 0.35, 0.8)
          for i = 0, 5 do g.rectangle("fill", x + w * (0.2 + i * 0.11), hy - 14, 6, 5) end
        end
      elseif k == "lighthouse" then
        g.polygon("fill", x, base, x + w * 0.2, base - h * 0.8, x + w * 0.8, base - h * 0.8, x + w, base)
        g.rectangle("fill", x + w * 0.1, base - h * 0.92, w * 0.8, h * 0.12)
        cone(g, x + w / 2, base - h * 0.92, w, h * 0.1)
        g.setColor(c[1] * 1.8, c[2] * 1.6, c[3] * 1.3)
        for i = 1, 3 do g.rectangle("fill", x + w * (0.08 + i * 0.04), base - h * 0.8 * i / 4, w * (0.84 - i * 0.08), 6) end
        g.setBlendMode("add")
        local a = t * 0.8 + sd
        local lx, ly = x + w / 2, base - h * 0.86
        g.setColor(0.25, 0.2, 0.08)
        g.polygon("fill", lx, ly - 2, lx, ly + 2, lx + cos(a) * 600, ly + 40, lx + cos(a) * 600, ly - 40)
        g.setBlendMode("alpha")
        g.setColor(1, 0.9, 0.5)
        g.circle("fill", lx, ly, 4)
      elseif k == "tavern" then
        g.rectangle("fill", x, base - h * 0.6, w, h * 0.6)
        g.polygon("fill", x - 6, base - h * 0.6, x + w * 0.3, base - h, x + w * 0.7, base - h, x + w + 6, base - h * 0.6)
        g.rectangle("fill", x + w + 4, base - h * 0.5, 16, 3)
        g.rectangle("fill", x + w + 8, base - h * 0.47, 12, 10)
        if lit then windows(g, x, base - h * 0.55, w, h * 0.5, sd, far, 16) end
      elseif k == "cliff" then
        g.polygon("fill", x, base, x + w * 0.1, base - h * 0.7, x + w * 0.3, base - h, x + w * 0.55, base - h * 0.9, x + w * 0.8, base - h * 0.95, x + w, base - h * 0.5, x + w, base)
        g.setColor(c[1] * 1.3, c[2] * 1.5, c[3] * 1.1)
        canopy(g, x + w * 0.4, base - h, w * 0.12, sd % 3)
      else
        g.rectangle("fill", x, base - h, w, h)
      end
    end
  end
end

-- drifting fireflies / will-o'-wisps / embers in screen space
local function motes(g, t, cam, n, col, rise)
  for i = 1, n do
    local px = ((i * 211 - cam * 0.6 + sin(t * 0.7 + i) * 30) % (SW + 40)) - 20
    local py
    if rise then py = SH - ((t * (20 + i % 5 * 8) + i * 97) % SH)
    else py = 260 + (i * 131) % 380 + sin(t * 1.3 + i * 2) * 14 end
    local a = 0.4 + 0.6 * math.abs(sin(t * 2 + i * 1.7))
    g.setBlendMode("add")
    g.setColor(col[1] * 0.25, col[2] * 0.25, col[3] * 0.25, 1)
    g.circle("fill", px, py, 7)
    g.setBlendMode("alpha")
    g.setColor(col[1], col[2], col[3], a)
    g.circle("fill", px, py, 1.8)
  end
end

local function bigMoon(g, x, y, r, col)
  g.setBlendMode("add")
  for i = 1, 5 do
    g.setColor(col[1] * 0.06, col[2] * 0.06, col[3] * 0.07)
    g.circle("fill", x, y, r + i * 22)
  end
  g.setBlendMode("alpha")
  g.setColor(col)
  g.circle("fill", x, y, r)
  g.setColor(col[1] * 0.85, col[2] * 0.85, col[3] * 0.88)
  g.circle("fill", x - r * 0.3, y - r * 0.2, r * 0.18)
  g.circle("fill", x + r * 0.25, y + r * 0.3, r * 0.12)
  g.circle("fill", x + r * 0.35, y - r * 0.35, r * 0.08)
end

-- rolling hills behind the village (thin vertical strips: cheap and smooth enough)
local function hills(g, cam, p, y, amp, col, seed)
  g.setColor(col)
  for x = 0, SW, 8 do
    local wx = x + cam * p
    local top = y - amp * (0.5 + 0.3 * sin(wx * 0.004 + seed) + 0.2 * sin(wx * 0.011 + seed * 2))
    g.rectangle("fill", x, top, 9, SH - top)
  end
end

-- a flickering candle flame
local function candle(g, x, y, t, s)
  s = s or 1
  local fl = sin(t * 11 + x) * 0.8
  g.setColor(0.85, 0.8, 0.68)
  g.rectangle("fill", x - 2 * s, y, 4 * s, 10 * s)
  g.setColor(1, 0.6, 0.15, 0.95)
  g.ellipse("fill", x, y - 4 * s, 2.5 * s, (5 + fl) * s)
  g.setColor(1, 0.95, 0.7)
  g.ellipse("fill", x, y - 3 * s, 1.1 * s, 2.5 * s)
  g.setBlendMode("add")
  g.setColor(0.14, 0.08, 0.02)
  g.circle("fill", x, y - 4 * s, 26 * s)
  g.setBlendMode("alpha")
end

local function skull(g, x, y, s, col)
  g.setColor(col)
  g.circle("fill", x, y, 6 * s)
  g.rectangle("fill", x - 4 * s, y + 3 * s, 8 * s, 5 * s)
  g.setColor(0, 0, 0, 0.8)
  g.circle("fill", x - 2.4 * s, y, 1.6 * s)
  g.circle("fill", x + 2.4 * s, y, 1.6 * s)
end

function Game:drawBackground()
  local g = love.graphics
  local L = self.level
  local st = L.st
  local cam = self.cam.x
  local t = self.time
  if st.id == "catacombe" then
    -- the Barrow Deep: vaulted crypts, skull niches, rows of candles
    g.setColor(0.06, 0.055, 0.06)
    g.rectangle("fill", 0, 0, SW, SH)
    for layer = 1, 2 do
      local p = layer == 1 and 0.18 or 0.4
      local span = layer == 1 and 220 or 320
      local shade = layer == 1 and 0.1 or 0.15
      local off = -(cam * p) % span
      for x = off - span, SW + span, span do
        g.setColor(shade * 1.05, shade, shade * 0.95)
        g.rectangle("fill", x, 0, span * 0.14, SH)
        g.arc("fill", "pie", x + span * 0.57, 210 + layer * 40, span * 0.45, pi, 2 * pi)
        g.setColor(0.06, 0.055, 0.06)
        g.arc("fill", "pie", x + span * 0.57, 220 + layer * 40, span * 0.38, pi, 2 * pi)
        g.rectangle("fill", x + span * 0.19, 220 + layer * 40, span * 0.76, SH)
        if layer == 2 then
          -- burial niches with skulls
          for r = 0, 2 do
            local nx, ny = x + span * 0.32, 300 + r * 70
            g.setColor(0.03, 0.03, 0.035)
            g.rectangle("fill", nx, ny, span * 0.5, 34, 12, 12)
            for k = 0, 3 do skull(g, nx + 14 + k * span * 0.12, ny + 18, 0.9, {0.42, 0.4, 0.34}) end
          end
        end
      end
    end
    local off = -(cam * 0.55) % 300
    for x = off - 300, SW + 300, 300 do
      g.setColor(0.13, 0.12, 0.12)
      g.rectangle("fill", x + 40, 250, 80, 10)
      for k = 0, 3 do candle(g, x + 50 + k * 20, 240 - (k % 2) * 4, t, 0.9) end
    end
    return
  elseif st.id == "cisterne" then
    -- the Drowned Grotto: stalactites, glowing crystals and mushrooms over black water
    g.setColor(0.03, 0.05, 0.08)
    g.rectangle("fill", 0, 0, SW, SH)
    for layer = 1, 3 do
      local p = ({0.15, 0.3, 0.5})[layer]
      local span = ({140, 200, 280})[layer]
      local shade = ({0.06, 0.09, 0.13})[layer]
      local off = -(cam * p) % span
      for x = off - span, SW + span, span do
        g.setColor(shade * 0.9, shade * 1.05, shade * 1.35)
        local len = 80 + ((floor((x + cam * p) / span) * 37) % 5) * 30 + layer * 20
        g.polygon("fill", x, 0, x + span * 0.35, 0, x + span * 0.18, len)
        g.polygon("fill", x + span * 0.5, 0, x + span * 0.7, 0, x + span * 0.6, len * 0.6)
        g.polygon("fill", x + span * 0.1, SH, x + span * 0.22, SH - len * 0.9, x + span * 0.34, SH)
      end
    end
    local off = -(cam * 0.38) % 360
    for x = off - 360, SW + 360, 360 do
      -- crystal clusters
      for k = 0, 2 do
        local cx2, cy2 = x + 80 + k * 22, 470 - k * 10
        local hgt = 50 + k * 18
        g.setColor(0.2, 0.55, 0.75, 0.85)
        g.polygon("fill", cx2 - 8, cy2, cx2, cy2 - hgt, cx2 + 8, cy2)
        g.setColor(0.6, 0.95, 1, 0.7)
        g.polygon("fill", cx2 - 2, cy2, cx2, cy2 - hgt + 6, cx2 + 3, cy2)
      end
      g.setBlendMode("add")
      g.setColor(0.04, 0.12, 0.16)
      g.circle("fill", x + 102, 430, 90)
      g.setBlendMode("alpha")
      -- glowing mushrooms
      for k = 0, 2 do
        local mx, my = x + 230 + k * 26, 500 + (k % 2) * 8
        g.setColor(0.3, 0.3, 0.38)
        g.rectangle("fill", mx - 2, my - 14, 4, 14)
        g.setColor(0.55, 0.9, 0.7, 0.9)
        g.arc("fill", "pie", mx, my - 14, 12 - k * 2, pi, 2 * pi)
      end
    end
    motes(g, t, cam, 18, {0.5, 1, 0.9})
    g.setColor(0.3, 0.7, 0.8, 0.12)
    for i = 0, 10 do
      local y = SH - 130 + i * 12
      g.rectangle("fill", (sin(t + i) * 40 - cam * 0.5) % SW, y, 80, 2)
      g.rectangle("fill", (sin(t * 0.7 + i * 2) * 40 - cam * 0.5 + SW / 2) % SW, y, 60, 2)
    end
    return
  elseif st.id == "palazzo" then
    -- the Lich's Citadel: black stone, gothic windows onto a violet moon, ghostfire braziers, skull banners
    g.setColor(0.05, 0.04, 0.07)
    g.rectangle("fill", 0, 0, SW, SH)
    local span = 380
    local off = -(cam * 0.3) % span
    for x = off - span, SW + span, span do
      -- lancet window
      local wx, wy, ww, wh = x + 140, 120, 110, 380
      g.setColor(0.12, 0.06, 0.2)
      g.rectangle("fill", wx, wy + 60, ww, wh - 60)
      g.arc("fill", "pie", wx + ww / 2, wy + 62, ww / 2, pi, 2 * pi)
      g.setColor(0.65, 0.45, 0.95, 0.85)
      g.circle("fill", wx + ww / 2, wy + 140, 26)
      g.setColor(0.12, 0.06, 0.2)
      g.circle("fill", wx + ww / 2 + 10, wy + 134, 22)
      g.setColor(0.03, 0.025, 0.05)
      g.setLineWidth(5)
      g.line(wx + ww / 2, wy + 20, wx + ww / 2, wy + wh)
      g.line(wx, wy + 230, wx + ww, wy + 230)
      g.setLineWidth(1)
      g.setColor(0.16, 0.13, 0.2)
      g.rectangle("fill", wx - 12, wy + wh, ww + 24, 14)
      -- skull banner
      g.setColor(0.28, 0.06, 0.3)
      g.polygon("fill", x + 10, 60, x + 80, 60, x + 80, 420, x + 45, 395, x + 10, 420)
      g.setColor(BRASS)
      g.rectangle("fill", x + 6, 56, 78, 6)
      skull(g, x + 45, 170, 2.2, {0.85, 0.82, 0.72})
      g.setColor(0.62, 0.36, 0.86)
      g.setLineWidth(3)
      g.line(x + 28, 214, x + 62, 236)
      g.line(x + 62, 214, x + 28, 236)
      g.setLineWidth(1)
    end
    motes(g, t, cam, 10, {0.7, 0.5, 1}, true)
    return
  elseif st.id == "basilica" then
    -- the Astral Sanctum: a starfield beyond white pillars, rotating rune circles, constellations
    g.setColor(0.04, 0.04, 0.1)
    g.rectangle("fill", 0, 0, SW, SH)
    stars(g, t, 160, SH, 1)
    g.setBlendMode("add")
    g.setColor(0.08, 0.04, 0.12)
    g.ellipse("fill", SW * 0.5 - cam * 0.02, 260, 520, 120)
    g.setColor(0.03, 0.06, 0.12)
    g.ellipse("fill", SW * 0.4 - cam * 0.02, 300, 380, 70)
    g.setBlendMode("alpha")
    local span = 420
    local off = -(cam * 0.4) % span
    for x = off - span, SW + span, span do
      local rx, ry = x + 260, 330
      g.setColor(0.9, 0.75, 0.35, 0.5)
      g.setLineWidth(2)
      g.circle("line", rx, ry, 90)
      g.circle("line", rx, ry, 70)
      for k = 0, 11 do
        local a = t * 0.2 + k * pi / 6
        local ax, ay = rx + cos(a) * 80, ry + sin(a) * 80
        g.polygon("line", ax, ay - 4, ax + 4, ay, ax, ay + 4, ax - 4, ay)
      end
      for k = 0, 5 do
        local a = -t * 0.3 + k * pi / 3
        local b = a + pi * 2 / 3
        g.line(rx + cos(a) * 70, ry + sin(a) * 70, rx + cos(b) * 70, ry + sin(b) * 70)
      end
      g.setLineWidth(1)
      -- marble pillar
      g.setColor(0.6, 0.6, 0.7)
      g.rectangle("fill", x + 40, 90, 36, SH)
      g.setColor(0.72, 0.72, 0.82)
      g.rectangle("fill", x + 46, 90, 6, SH)
      g.setColor(BRASS)
      g.rectangle("fill", x + 32, 82, 52, 10)
      g.rectangle("fill", x + 32, 520, 52, 8)
    end
    motes(g, t, cam, 14, {1, 0.9, 0.55}, true)
    return
  end

  skyGradient(g, st.sky)
  local id = st.id
  if id == "rovine" or id == "laguna" then
    stars(g, t, id == "rovine" and 120 or 40, 360, id == "rovine" and 1 or 0.4)
    bigMoon(g, SW * 0.72 - cam * 0.01, id == "rovine" and 150 or 190, id == "rovine" and 60 or 42,
      id == "rovine" and {0.92, 0.94, 1} or {0.85, 0.95, 0.75})
  elseif id == "cantiere" then
    -- a sky glowing from below with the forges' heat
    g.setBlendMode("add")
    for i = 1, 6 do
      g.setColor(0.08, 0.03, 0.0)
      g.ellipse("fill", SW * 0.5, SH, 700 - i * 60, 300 - i * 20)
    end
    g.setBlendMode("alpha")
  else
    local sunY = (id == "monastero" or id == "porto") and 170 or 470
    g.setBlendMode("add")
    for i = 1, 6 do
      g.setColor(0.1, 0.07, 0.03, 0.5)
      g.circle("fill", SW * 0.68 - cam * 0.01, sunY, 40 + i * 30)
    end
    g.setBlendMode("alpha")
    g.setColor(1, 0.86, 0.55, 0.92)
    g.circle("fill", SW * 0.68 - cam * 0.01, sunY, 36)
  end
  -- painted clouds (mist banks over the marsh)
  for _, cl in ipairs(self.clouds) do
    local x = (cl.x - cam * cl.p + t * 8 * cl.s) % (SW + 400) - 200
    local col = id == "citta" and {1, 0.75, 0.7, 0.35} or id == "porto" and {1, 1, 1, 0.55}
      or id == "monastero" and {0.92, 0.94, 1, 0.45} or id == "laguna" and {0.6, 0.75, 0.62, 0.22}
      or id == "cantiere" and {0.2, 0.08, 0.06, 0.5} or {0.35, 0.4, 0.6, 0.2}
    g.setColor(col)
    g.ellipse("fill", x, cl.y, 110 * cl.s, 18 * cl.s)
    g.ellipse("fill", x + 50 * cl.s, cl.y - 8 * cl.s, 70 * cl.s, 16 * cl.s)
    g.ellipse("fill", x - 40 * cl.s, cl.y - 4 * cl.s, 60 * cl.s, 14 * cl.s)
  end
  if id == "citta" then
    -- distant birds and rolling green hills
    g.setColor(0.2, 0.15, 0.25, 0.7)
    g.setLineWidth(1.5)
    for i = 1, 5 do
      local bx = ((t * 30 + i * 140 - cam * 0.05) % (SW + 200)) - 100
      local by = 120 + (i * 37) % 80 + sin(t * 2 + i) * 6
      local f = sin(t * 8 + i) * 4
      g.line(bx - 8, by - f, bx, by, bx + 8, by - f)
    end
    g.setLineWidth(1)
    hills(g, cam, 0.05, SH - 170, 90, {0.36, 0.33, 0.5}, 1)
    hills(g, cam, 0.1, SH - 110, 70, {0.27, 0.34, 0.33}, 4)
  elseif id == "monastero" then
    -- falling snow
    g.setColor(1, 1, 1, 0.75)
    for i = 1, 70 do
      local sx = ((i * 97 + t * 20 + sin(t + i) * 20 - cam * 0.3) % SW)
      local sy = ((i * 53 + t * (40 + i % 5 * 10)) % SH)
      g.circle("fill", sx, sy, 1 + (i % 3) * 0.6)
    end
  end
  if id == "laguna" or id == "porto" then
    local wy = SH - 120
    g.setColor(id == "laguna" and {0.05, 0.09, 0.07} or {0.16, 0.34, 0.5})
    g.rectangle("fill", 0, wy, SW, 120)
    for i = 0, 6 do
      local y = wy + 6 + i * 16
      local c = id == "laguna" and {0.4, 0.6, 0.4, 0.22} or {0.85, 0.95, 1, 0.35}
      g.setColor(c)
      for x = -((cam * 0.3) % 80), SW, 80 do g.rectangle("fill", x + sin(t + i + x * 0.02) * 8, y, 34, 2) end
    end
  end
  self:drawSkyline()
  if id == "citta" then motes(g, t, cam, 16, {1, 0.95, 0.5})
  elseif id == "rovine" then motes(g, t, cam, 18, {0.55, 1, 0.9})
  elseif id == "laguna" then motes(g, t, cam, 12, {0.55, 1, 0.5})
  elseif id == "cantiere" then motes(g, t, cam, 26, {1, 0.55, 0.2}, true) end
  -- low haze
  for i = 0, 5 do
    g.setColor(st.sky[3][1], st.sky[3][2], st.sky[3][3], id == "laguna" and 0.1 or 0.06)
    g.rectangle("fill", 0, SH - 220 + i * 30, SW, 220)
  end
end

------------------------------------------------------------------------------ the level
local MATERIAL = {
  citta = "field", rovine = "elven", catacombe = "crypt", cisterne = "cave", cantiere = "dwarf",
  monastero = "ashlar", laguna = "peat", porto = "plank", palazzo = "obsidian", basilica = "marble",
}

function Game:drawLevel()
  local g = love.graphics
  local L, T = self.level, self.level.TILE
  local st = L.st
  local stone, trim = st.stone, st.cornice
  local mat = MATERIAL[st.id] or "ashlar"
  local snow = st.id == "monastero"
  local time = self.time
  local c1 = math.max(1, floor(self.cam.x / T))
  local c2 = math.min(L.W, c1 + math.ceil(SW / T) + 2)
  if st.water then
    local wy = (L.H - 2.4) * T
    local bog = st.id == "laguna"
    g.setColor(bog and {0.06, 0.1, 0.07} or st.id == "porto" and {0.1, 0.26, 0.38} or {0.04, 0.1, 0.14})
    g.rectangle("fill", self.cam.x - 20, wy, SW + 40, SH)
    for i = 0, 3 do
      local y = wy + 6 + i * 14
      for x = floor(self.cam.x / 64) * 64, self.cam.x + SW, 64 do
        if bog then g.setColor(0.35, 0.55, 0.3, 0.3)
        elseif st.id == "porto" then g.setColor(0.8, 0.95, 1, 0.4)
        else g.setColor(0.35, 0.75, 0.85, 0.35) end
        g.rectangle("fill", x + sin(time * 2 + x * 0.05 + i) * 12, y, 26, 2)
      end
    end
    if bog then
      -- lily pads
      for x = floor(self.cam.x / 150) * 150, self.cam.x + SW, 150 do
        g.setColor(0.2, 0.45, 0.22)
        g.arc("fill", "pie", x + 40, wy + 10, 9, 0.4, pi * 2 - 0.1)
      end
    end
  end
  for c = c1, c2 do
    local col = L.tiles[c]
    local px = (c - 1) * T
    local arena = L.arenaX and px >= L.arenaX - T
    local gate = (c == L.gateCol and L.gateClosed)
                 or (L.exitDoorCol and not L.exitOpen and (c == L.exitDoorCol or c == L.exitDoorCol + 1) and px >= L.arenaEndX - T)
    local depth = 0
    for r = 1, L.H do
      local t = col[r]
      local py = (r - 1) * T
      if t == 1 then
        if gate then
          -- portcullis: black iron lattice over a dark archway, with spiked tips
          g.setColor(0.05, 0.04, 0.07)
          g.rectangle("fill", px, py, T, T)
          g.setColor(0.32, 0.31, 0.36)
          g.rectangle("fill", px + 4, py, 5, T)
          g.rectangle("fill", px + T - 9, py, 5, T)
          g.rectangle("fill", px, py + T / 2 - 2, T, 4)
          g.setColor(0.5, 0.48, 0.55)
          g.circle("fill", px + 6.5, py + T / 2, 2)
          g.circle("fill", px + T - 6.5, py + T / 2, 2)
          if r % 5 == 0 then hazard(g, px, py + 8, T, 12) end
        else
          local above = col[r - 1] or 0
          local top = above ~= 1 and above ~= 3
          if top then depth = 0 else depth = depth + 1 end
          local shade = math.max(0.3, 1 - depth * 0.12)
          if st.ceiling and r < 8 then shade = 0.5 end
          local v = ((c * 7 + r * 13) % 5) * 0.012
          local sr, sg, sb = (stone[1] + v) * shade, (stone[2] + v) * shade, (stone[3] + v) * shade
          local hsh = (c * 37 + r * 91) % 17
          g.setColor(sr, sg, sb)
          g.rectangle("fill", px, py, T, T)
          if arena and st.final and top then
            -- a sigil floor: gold inlay on dark stone
            g.setColor(0.1, 0.08, 0.14)
            g.rectangle("fill", px, py, T, T)
            g.setColor(BRASS[1] * 0.85, BRASS[2] * 0.85, BRASS[3] * 0.85)
            g.rectangle("fill", px, py, T, 3)
            g.polygon("line", px + T / 2, py + 6, px + T - 6, py + T / 2 + 2, px + T / 2, py + T - 2, px + 6, py + T / 2 + 2)
          elseif mat == "field" or mat == "ashlar" or mat == "elven" then
            -- dressed stone blocks, staggered; elven stone is pale and carved with leaves
            g.setColor(sr * 0.62, sg * 0.62, sb * 0.66)
            g.rectangle("fill", px, py + T / 2 - 1, T, 2)
            local o = (r % 2 == 0) and 0 or T / 2
            g.rectangle("fill", px + o, py, 2, T / 2)
            g.rectangle("fill", px + (o + T / 2) % T, py + T / 2, 2, T / 2)
            g.setColor(sr * 1.15, sg * 1.15, sb * 1.15, 0.6)
            g.rectangle("fill", px + 2, py + 1, T - 4, 2)
            if mat == "elven" and hsh == 3 then
              g.setColor(0.45, 0.65, 0.55, 0.6)
              g.arc("line", "open", px + T / 2, py + T / 2 + 4, 7, pi, 2 * pi)
              g.line(px + T / 2, py + T / 2 + 4, px + T / 2, py + T / 2 - 6)
            elseif mat == "field" and hsh == 7 then
              g.setColor(0.3, 0.42, 0.24, 0.7)
              g.circle("fill", px + 8, py + 8, 4)
            end
          elseif mat == "crypt" then
            g.setColor(sr * 0.55, sg * 0.55, sb * 0.6)
            for k = 0, 3 do
              local yy = py + k * 8
              g.rectangle("fill", px, yy + 7, T, 1.5)
              local o = (k + r) % 2 == 0 and 0 or 8
              g.rectangle("fill", px + o, yy, 1.5, 8)
              g.rectangle("fill", px + o + 16, yy, 1.5, 8)
            end
            if hsh == 4 and not top then skull(g, px + T / 2, py + T / 2, 1, {sr * 1.8, sg * 1.75, sb * 1.6}) end
          elseif mat == "cave" then
            -- rough rock with glowing moss
            g.setColor(sr * 0.75, sg * 0.75, sb * 0.8)
            g.polygon("fill", px + 3, py + 10, px + 12, py + 4, px + 18, py + 14, px + 8, py + 20)
            g.polygon("fill", px + 18, py + 20, px + 28, py + 16, px + 30, py + 28, px + 20, py + 30)
            if hsh < 3 then
              g.setColor(0.4, 0.95, 0.8, 0.75)
              g.circle("fill", px + 22, py + 8, 2)
              g.circle("fill", px + 25, py + 11, 1.4)
            end
          elseif mat == "dwarf" then
            -- great carved blocks with gold rune bands and lava-lit seams
            g.setColor(sr * 0.55, sg * 0.5, sb * 0.5)
            g.rectangle("line", px + 0.5, py + 0.5, T - 1, T - 1)
            if r % 3 == 0 then
              g.setColor(BRASS[1] * 0.75, BRASS[2] * 0.7, BRASS[3] * 0.6)
              g.rectangle("fill", px, py + 13, T, 4)
              g.setColor(0.2, 0.12, 0.1)
              g.rectangle("fill", px + (c % 2) * 14 + 6, py + 14, 3, 2)
            end
            if hsh == 2 then
              g.setColor(1, 0.45, 0.1, 0.55 + 0.3 * sin(time * 3 + c))
              g.line(px + 6, py + 4, px + 14, py + 12, px + 12, py + 22)
            end
          elseif mat == "peat" then
            -- dark bog earth threaded with roots
            g.setColor(sr * 0.7, sg * 0.75, sb * 0.6)
            if hsh % 3 == 0 then g.line(px + 4, py + 6, px + 14, py + 14, px + 26, py + 12) end
            if hsh == 5 then g.circle("fill", px + 20, py + 22, 3) end
          elseif mat == "plank" then
            -- weathered dock planks
            g.setColor(0.42, 0.28, 0.18)
            g.rectangle("fill", px, py, T, T)
            g.setColor(0.3, 0.19, 0.12)
            for k = 0, 3 do g.rectangle("fill", px, py + k * 8 + 7, T, 1.5) end
            g.rectangle("fill", px + ((c * 11 + r * 5) % 3) * 10 + 2, py, 1.5, T)
            g.setColor(0.2, 0.2, 0.22)
            g.circle("fill", px + 4, py + 3, 1)
            g.circle("fill", px + T - 4, py + 3, 1)
          elseif mat == "obsidian" then
            g.setColor(0.52, 0.28, 0.8, 0.35 + 0.15 * sin(time * 1.5 + c * 0.7))
            g.line(px + ((c * 13) % T), py, px + ((c * 13 + 9) % T), py + T / 2, px + ((c * 13 + 3) % T), py + T)
            g.setColor(sr * 0.6, sg * 0.6, sb * 0.6)
            g.rectangle("line", px + 0.5, py + 0.5, T - 1, T - 1)
          elseif mat == "marble" then
            g.setColor(sr * 1.2, sg * 1.2, sb * 1.25, 0.5)
            g.line(px + ((c * 13) % T), py, px + ((c * 13 + 9) % T), py + T)
            if (c % 3) == 0 then
              g.setColor(BRASS[1] * 0.8, BRASS[2] * 0.8, BRASS[3] * 0.8)
              g.rectangle("fill", px + T / 2 - 1, py, 2, T)
            end
          end
          if top and not (st.ceiling and r == 1) then
            if snow then
              g.setColor(0.93, 0.95, 1)
              g.rectangle("fill", px, py - 2, T, 6, 2, 2)
              g.circle("fill", px + 8 + (c % 3) * 6, py + 4, 3)
            elseif mat == "field" or mat == "elven" or mat == "peat" then
              -- a turf / moss lip with grass tufts
              g.setColor(trim)
              g.rectangle("fill", px, py - 1, T, 6)
              g.setColor(trim[1] * 1.25, trim[2] * 1.25, trim[3] * 1.2)
              for k = 0, 3 do
                local gx = px + 3 + k * 8 + (c * 3 + k) % 3
                g.polygon("fill", gx, py, gx + 2, py - 5 - (c + k) % 3, gx + 4, py)
              end
              if mat == "field" and hsh == 1 then
                g.setColor(1, 0.85, 0.3)
                g.circle("fill", px + 14, py - 4, 2)
              elseif mat == "elven" and hsh == 1 then
                g.setColor(0.6, 1, 0.9, 0.7 + 0.3 * sin(time * 2 + c))
                g.circle("fill", px + 14, py - 4, 1.8)
              end
            elseif mat == "plank" then
              g.setColor(0.55, 0.38, 0.24)
              g.rectangle("fill", px, py, T, 4)
            else
              g.setColor(trim)
              g.rectangle("fill", px, py, T, 4)
              g.setColor(0, 0, 0, 0.35)
              g.rectangle("fill", px, py + 4, T, 2)
            end
          end
        end
      elseif t == 2 then
        -- wooden plank bridge on rope
        g.setColor(0.5, 0.34, 0.2)
        g.rectangle("fill", px, py, T, 6)
        g.setColor(0.33, 0.21, 0.12)
        for gx = px + 7, px + T - 1, 8 do g.rectangle("fill", gx, py, 1.5, 6) end
        g.rectangle("fill", px, py + 6, T, 1.5)
        local edge = (L.tiles[c - 1] or {})[r] ~= 2 or (L.tiles[c + 1] or {})[r] ~= 2
        if edge or c % 3 == 0 then
          g.setColor(0.4, 0.27, 0.16)
          g.rectangle("fill", px + T / 2 - 1.5, py - 12, 3, 12)
        end
        g.setColor(0.72, 0.62, 0.42)
        g.setLineWidth(1.5)
        g.line(px, py - 10 + sin(c) * 1.5, px + T, py - 10 + sin(c + 1) * 1.5)
        g.setLineWidth(1)
      elseif t == 3 then
        -- a thorn pit: iron spikes and briars
        g.setColor(stone[1] * 0.45, stone[2] * 0.45, stone[3] * 0.5)
        g.rectangle("fill", px, py + 12, T, T - 12)
        for k = 0, 3 do
          local sx = px + 2 + k * 8
          g.setColor(0.55, 0.55, 0.62)
          g.polygon("fill", sx, py + 14, sx + 3, py + 1, sx + 6, py + 14)
          g.setColor(0.85, 0.85, 0.9)
          g.line(sx + 3, py + 2, sx + 3, py + 8)
        end
        g.setColor(0.25, 0.35, 0.18)
        g.setLineWidth(2)
        g.line(px, py + 12, px + 8, py + 8, px + 16, py + 13, px + 24, py + 7, px + T, py + 11)
        g.setLineWidth(1)
        if sin(time * 2 + c) > 0.9 then
          g.setColor(0.9, 0.2, 0.2, 0.7)
          g.circle("fill", px + 11, py + 4, 1.5)
        end
      elseif t == 4 then
        if st.id == "laguna" or st.id == "porto" or st.id == "cisterne" then
          -- a stilt platform: a plank deck across the whole group of posts, poles and bracing below
          local topR = (col[r - 1] or 0) ~= 4
          local lN = ((L.tiles[c - 1] or {})[r] or 0) == 4
          local rN = ((L.tiles[c + 1] or {})[r] or 0) == 4
          g.setColor(0.3, 0.2, 0.13)
          g.rectangle("fill", px + 10, py, T - 20, T)
          g.setColor(0.22, 0.14, 0.09)
          g.rectangle("fill", px + 10, py, 3, T)
          if rN and not topR then
            g.setColor(0.26, 0.17, 0.1)
            g.setLineWidth(2)
            g.line(px + T / 2, py + 4, px + T * 1.5, py + T - 4)
            g.setLineWidth(1)
          end
          if topR then
            local x0 = lN and px or px + 2
            local x1 = rN and px + T or px + T - 2
            g.setColor(0.5, 0.34, 0.2)
            g.rectangle("fill", x0, py, x1 - x0, 9, lN and 0 or 3, lN and 0 or 3)
            g.setColor(0.36, 0.24, 0.14)
            g.rectangle("fill", x0, py + 7, x1 - x0, 2)
            g.rectangle("fill", px + ((c * 7) % 3) * 9 + 6, py, 1.5, 7)
            g.setColor(0.62, 0.44, 0.27)
            g.rectangle("fill", x0, py, x1 - x0, 2)
            g.setColor(0.7, 0.6, 0.4)
            g.rectangle("fill", px + 9, py + 13, T - 18, 3)
          end
        else
          -- a carved stone column
          g.setColor(stone[1] * 0.8, stone[2] * 0.8, stone[3] * 0.85)
          g.rectangle("fill", px + 6, py, T - 12, T)
          g.setColor(stone[1] * 1.05, stone[2] * 1.05, stone[3] * 1.1)
          g.rectangle("fill", px + 9, py, 3, T)
          g.rectangle("fill", px + 17, py, 3, T)
          if (col[r - 1] or 0) ~= 4 then
            g.setColor(trim)
            g.rectangle("fill", px + 2, py, T - 4, 6)
          end
        end
      elseif t == 5 then
        -- galleon hull: tarred planks, gilded rail at the top
        local top = (col[r - 1] or 0) ~= 5
        local low = r > L.H - 3
        g.setColor(low and {0.24, 0.13, 0.1} or {0.38, 0.24, 0.15})
        g.rectangle("fill", px, py, T, T)
        g.setColor(0, 0, 0, 0.3)
        for k = 0, 3 do g.rectangle("fill", px, py + k * 8 + 7, T, 1.2) end
        if top then
          g.setColor(BRASS[1] * 0.8, BRASS[2] * 0.7, BRASS[3] * 0.5)
          g.rectangle("fill", px, py, T, 5)
          g.setColor(0.08, 0.05, 0.04)
          g.rectangle("fill", px, py + 5, T, 2)
        elseif r % 3 == 0 and c % 4 == 0 then
          g.setColor(0.1, 0.07, 0.06)
          g.rectangle("fill", px + 9, py + 9, 14, 12, 3, 3)
        end
      end
    end
  end
  -- barricades of crates and barrels in front of fortified spots
  for _, sb in ipairs(L.sandbags or {}) do
    if sb.x > self.cam.x - 80 and sb.x < self.cam.x + SW + 80 then
      local bx, by = sb.x - 4, sb.y + T
      g.setColor(0.45, 0.3, 0.18)
      g.rectangle("fill", bx, by - 22, 24, 22)
      g.setColor(0.3, 0.19, 0.11)
      g.rectangle("line", bx + 0.5, by - 21.5, 23, 21)
      g.line(bx, by - 22, bx + 24, by)
      g.setColor(0.4, 0.26, 0.15)
      g.rectangle("fill", bx + 28, by - 26, 20, 26, 6, 6)
      g.setColor(0.25, 0.24, 0.27)
      g.rectangle("fill", bx + 28, by - 20, 20, 3)
      g.rectangle("fill", bx + 28, by - 8, 20, 3)
      g.setColor(0.45, 0.3, 0.18)
      g.rectangle("fill", bx + 8, by - 38, 20, 16)
      g.setColor(0.3, 0.19, 0.11)
      g.rectangle("line", bx + 8.5, by - 37.5, 19, 15)
    end
  end
end

------------------------------------------------------------------------------ props
function Game:drawMoversAndProps()
  local g = love.graphics
  local L = self.level
  local x0, x1 = self.cam.x - 200, self.cam.x + SW + 200
  local time = self.time
  for _, sh in ipairs(L.ships or {}) do
    if sh.x2 > x0 and sh.x1 < x1 then
      -- galleon rigging: a mainmast with two square sails, a stern castle and a black flag
      local mx = sh.mast
      local deck = sh.deck
      g.setColor(0.32, 0.2, 0.12)
      g.rectangle("fill", mx - 46, deck - 46, 92, 46)
      g.setColor(BRASS[1] * 0.8, BRASS[2] * 0.7, BRASS[3] * 0.5)
      g.rectangle("fill", mx - 50, deck - 50, 100, 5)
      g.setColor(1, 0.72, 0.32, 0.75)
      for k = 0, 3 do g.rectangle("fill", mx - 36 + k * 22, deck - 34, 10, 8, 3, 3) end
      g.setColor(0.3, 0.2, 0.12)
      g.setLineWidth(5)
      g.line(mx, deck - 50, mx, deck - 250)
      g.setLineWidth(3)
      g.line(mx - 60, deck - 220, mx + 60, deck - 220)
      g.line(mx - 50, deck - 140, mx + 50, deck - 140)
      g.setLineWidth(1)
      g.setColor(0.55, 0.45, 0.32)
      g.line(mx, deck - 250, sh.x1, deck)
      g.line(mx, deck - 250, sh.x2, deck)
      local billow = sin(time * 1.4) * 5
      g.setColor(0.88, 0.83, 0.7)
      g.polygon("fill", mx - 58, deck - 218, mx + 58, deck - 218, mx + 52 + billow, deck - 150, mx - 52 + billow, deck - 150)
      g.polygon("fill", mx - 48, deck - 138, mx + 48, deck - 138, mx + 44 + billow, deck - 70, mx - 44 + billow, deck - 70)
      g.setColor(0.7, 0.18, 0.16)
      g.rectangle("fill", mx - 58, deck - 190, 116, 8)
      g.setColor(0.08, 0.07, 0.08)
      g.polygon("fill", mx, deck - 260, mx + 30, deck - 255 + sin(time * 3) * 3, mx + 30, deck - 238, mx, deck - 242)
      skull(g, mx + 14, deck - 251, 0.7, {0.9, 0.88, 0.8})
    end
  end
  for _, m in ipairs(L.movers) do
    local mx, my = L:moverPos(m)
    if mx > x0 and mx < x1 then
      if m.kind == "gondola" then
        -- a log raft with a lantern on a pole
        g.setColor(0.36, 0.24, 0.14)
        for k = 0, 3 do g.rectangle("fill", mx - 8, my - 4 + k * 4, m.w + 16, 4, 2, 2) end
        g.setColor(0.25, 0.16, 0.1)
        for k = 0, 4 do g.rectangle("fill", mx - 6 + k * (m.w + 10) / 4, my - 4, 2, 14) end
        g.setColor(0.7, 0.6, 0.4)
        g.rectangle("fill", mx - 2, my - 2, 3, 12)
        g.rectangle("fill", mx + m.w - 1, my - 2, 3, 12)
        g.setColor(0.3, 0.2, 0.13)
        g.rectangle("fill", mx + m.w / 2 - 1.5, my - 36, 3, 32)
        g.setColor(0.55, 1, 0.5)
        g.circle("fill", mx + m.w / 2, my - 38, 3.5)
        g.setBlendMode("add")
        g.setColor(0.05, 0.12, 0.04)
        g.circle("fill", mx + m.w / 2, my - 38, 28)
        g.setBlendMode("alpha")
      elseif m.kind == "lift" then
        -- a wooden platform hauled on chains
        g.setColor(0.4, 0.4, 0.45)
        g.setLineWidth(2)
        g.line(mx + 6, my, mx + 6, self.cam.y - 10)
        g.line(mx + m.w - 6, my, mx + m.w - 6, self.cam.y - 10)
        g.setLineWidth(1)
        g.setColor(0.45, 0.3, 0.18)
        g.rectangle("fill", mx, my, m.w, 8)
        g.setColor(0.3, 0.2, 0.12)
        for k = 0, 4 do g.rectangle("fill", mx + k * (m.w - 2) / 4, my, 2, 8) end
        g.setColor(0.32, 0.31, 0.36)
        g.rectangle("fill", mx, my + 8, m.w, 3)
      else
        -- a floating rune stone, humming in place
        g.setColor(0.4, 0.38, 0.46)
        g.polygon("fill", mx, my, mx + m.w, my, mx + m.w - 10, my + 14, mx + m.w / 2, my + 22, mx + 10, my + 14)
        g.setColor(0.55, 0.52, 0.62)
        g.rectangle("fill", mx, my, m.w, 4)
        g.setColor(0.55, 0.85, 1, 0.6 + 0.3 * sin(time * 3 + mx * 0.01))
        for k = 1, 3 do
          local rx = mx + k * m.w / 4
          g.polygon("line", rx, my + 6, rx + 4, my + 10, rx, my + 14, rx - 4, my + 10)
        end
        g.setBlendMode("add")
        g.setColor(0.04, 0.08, 0.12)
        g.ellipse("fill", mx + m.w / 2, my + 26, m.w * 0.5, 8)
        g.setBlendMode("alpha")
      end
    end
  end
  local ghostfire = L.st.id == "palazzo"
  for _, tc in ipairs(L.torches) do
    if tc.x > x0 and tc.x < x1 then
      -- wall sconce with a living flame (violet ghostfire in the Lich's Citadel)
      local fc = ghostfire and {0.7, 0.45, 1} or {1, 0.62, 0.22}
      g.setBlendMode("add")
      for k = 1, 4 do
        g.setColor(fc[1] * 0.05, fc[2] * 0.05, fc[3] * 0.05)
        g.circle("fill", tc.x, tc.y - 6, 14 + k * 14 + sin(time * 6 + tc.x) * 1.5)
      end
      g.setBlendMode("alpha")
      g.setColor(0.25, 0.22, 0.2)
      g.polygon("fill", tc.x - 7, tc.y - 4, tc.x + 7, tc.y - 4, tc.x + 3, tc.y + 6, tc.x - 3, tc.y + 6)
      g.rectangle("fill", tc.x - 1.5, tc.y + 6, 3, 10)
      local fl = sin(time * 12 + tc.x) * 1.5
      g.setColor(fc)
      g.ellipse("fill", tc.x, tc.y - 10, 5, 9 + fl)
      g.setColor(1, 0.95, 0.8)
      g.ellipse("fill", tc.x, tc.y - 8, 2, 4)
    end
  end
  if L.exitX and L.exitX > x0 and L.exitX < x1 then
    -- the waystone: a standing stone arch with a swirling portal
    local x, y = L.exitX, L.exitY
    g.setBlendMode("add")
    g.setColor(0.08, 0.12, 0.22)
    g.circle("fill", x, y - 70, 90 + sin(time * 2) * 6)
    g.setBlendMode("alpha")
    g.setColor(0.4, 0.4, 0.46)
    g.rectangle("fill", x - 58, y - 140, 24, 140)
    g.rectangle("fill", x + 34, y - 140, 24, 140)
    g.rectangle("fill", x - 66, y - 160, 132, 24, 4, 4)
    g.setColor(0.28, 0.28, 0.34)
    g.rectangle("fill", x - 58, y - 140, 6, 140)
    g.rectangle("fill", x + 52, y - 140, 6, 140)
    -- the swirl
    for k = 0, 7 do
      local r = 44 - k * 5
      g.setColor(0.35 + k * 0.06, 0.55 + k * 0.05, 1, 0.35 + k * 0.07)
      g.ellipse("fill", x, y - 66, r * 0.75, r * 1.4)
    end
    g.setColor(1, 1, 1, 0.8)
    g.setLineWidth(2)
    for k = 0, 2 do
      local a = time * 2 + k * pi * 2 / 3
      g.arc("line", "open", x, y - 66, 24, a, a + 1.4)
    end
    g.setLineWidth(1)
    g.setColor(0.6, 0.85, 1, 0.7 + 0.3 * sin(time * 4))
    for k = 0, 3 do
      local ry = y - 120 + k * 30
      g.polygon("line", x - 46, ry - 5, x - 42, ry, x - 46, ry + 5, x - 50, ry)
      g.polygon("line", x + 46, ry - 5, x + 50, ry, x + 46, ry + 5, x + 42, ry)
    end
    local nxt = D.stages[L.stage + 1]
    if nxt then
      g.setFont(Fonts.tiny)
      g.setColor(PAPER)
      g.printf(nxt.name:upper(), x - 60, y - 186, 120, "center")
    end
  end
end

-- the wandering merchant: a hooded peddler with a lantern, beside a donkey cart under a striped awning
function Game:drawStall(s)
  local g = love.graphics
  local x, y, t = s.x, s.y, self.time
  g.setColor(0.36, 0.25, 0.15)
  g.rectangle("fill", x - 46, y - 92, 4, 92)
  g.rectangle("fill", x + 42, y - 92, 4, 92)
  -- the merchant: hooded robe, long beard, a pointed hat
  g.setColor(0.32, 0.24, 0.42)
  g.polygon("fill", x - 12, y - 30, x - 8, y - 62, x + 8, y - 62, x + 12, y - 30)
  g.setColor(0.86, 0.72, 0.56)
  g.circle("fill", x, y - 67, 7)
  g.setColor(0.9, 0.9, 0.88)
  g.polygon("fill", x - 5, y - 64, x + 5, y - 64, x, y - 50)
  g.setColor(0.32, 0.24, 0.42)
  g.polygon("fill", x - 12, y - 70, x + 3, y - 96, x + 12, y - 70)
  g.setColor(BRASS)
  g.circle("fill", x + 3, y - 96, 2)
  g.setColor(0.2, 0.16, 0.26)
  g.ellipse("fill", x, y - 70, 13, 3)
  -- cart and goods
  g.setColor(0.42, 0.28, 0.16)
  g.rectangle("fill", x - 44, y - 34, 88, 26)
  g.setColor(0.3, 0.2, 0.11)
  for k = 0, 3 do g.rectangle("fill", x - 44 + k * 22, y - 34, 2, 26) end
  g.setColor(0.28, 0.18, 0.1)
  g.circle("fill", x - 30, y - 6, 8)
  g.circle("fill", x + 30, y - 6, 8)
  g.setColor(0.5, 0.36, 0.2)
  g.circle("line", x - 30, y - 6, 5)
  g.circle("line", x + 30, y - 6, 5)
  -- wares: potions, a scroll, a sword
  for k, pc in ipairs({{0.85, 0.2, 0.25}, {0.3, 0.55, 0.95}, {0.4, 0.85, 0.4}}) do
    local bx = x - 38 + k * 10
    g.setColor(pc)
    g.circle("fill", bx, y - 39, 4)
    g.rectangle("fill", bx - 1.5, y - 47, 3, 5)
  end
  g.setColor(0.92, 0.86, 0.7)
  g.rectangle("fill", x + 2, y - 42, 12, 7, 3, 3)
  g.setColor(0.8, 0.82, 0.88)
  g.setLineWidth(2)
  g.line(x + 18, y - 38, x + 38, y - 52)
  g.setLineWidth(1)
  g.setColor(BRASS)
  g.line(x + 20, y - 44, x + 24, y - 36)
  -- striped awning
  for k = 0, 5 do
    g.setColor(k % 2 == 0 and {0.7, 0.18, 0.2} or {0.92, 0.86, 0.7})
    local ax = x - 54 + k * 18
    g.polygon("fill", ax, y - 104, ax + 18, y - 104, ax + 18, y - 90 + sin(t * 2 + k) * 1.2, ax, y - 90 + sin(t * 2 + k - 1) * 1.2)
  end
  -- hanging lantern
  g.setColor(0.25, 0.22, 0.2)
  g.line(x + 30, y - 90, x + 30, y - 80)
  g.rectangle("fill", x + 26, y - 80, 8, 10, 2, 2)
  g.setColor(1, 0.75, 0.35)
  g.rectangle("fill", x + 28, y - 78, 4, 6)
  g.setBlendMode("add")
  g.setColor(0.12, 0.07, 0.02)
  g.circle("fill", x + 30, y - 75, 36)
  g.setBlendMode("alpha")
  if self.nearShop == s and not self.shop then
    g.setFont(Fonts.tiny)
    local txt = "Q: trade with the merchant"
    local tw = Fonts.tiny:getWidth(txt) + 20
    panel(x - tw / 2, y - 140, tw, 24, 0.92)
    g.setColor(PAPER)
    g.printf(txt, x - 120, y - 136, 240, "center")
  end
end

-- a rolled spell scroll with a wax seal
local function canister(g, x, y, t)
  g.setBlendMode("add")
  g.setColor(0.06, 0.05, 0.12)
  g.circle("fill", x, y, 20 + sin(t * 4) * 2)
  g.setBlendMode("alpha")
  g.setColor(0.9, 0.84, 0.68)
  g.rectangle("fill", x - 10, y - 6, 20, 12)
  g.setColor(0.78, 0.7, 0.52)
  g.circle("fill", x - 10, y, 6)
  g.circle("fill", x + 10, y, 6)
  g.setColor(0.6, 0.52, 0.38)
  g.circle("line", x - 10, y, 3)
  g.setColor(0.75, 0.15, 0.15)
  g.circle("fill", x + 2, y + 6, 4)
  g.setColor(0.6, 0.45, 1, 0.6 + 0.4 * sin(t * 5))
  g.line(x - 5, y - 2, x + 6, y - 2)
end

-- Relic and blessing icons: a dark medallion with a gold rim and a glyph of its own for each id.
local GLYPH = {}
local function star5(g, x, y, r, mode)
  local pts = {}
  for k = 0, 9 do
    local a = -pi / 2 + k * pi / 5
    local rr = (k % 2 == 0) and r or r * 0.45
    pts[#pts + 1], pts[#pts + 2] = x + cos(a) * rr, y + sin(a) * rr
  end
  g.polygon(mode or "fill", pts)
end
local function feather(g, x, y, k, c1, c2)
  g.setColor(c1)
  g.polygon("fill", x - 6 * k, y + 7 * k, x - 2 * k, y - 2 * k, x + 5 * k, y - 8 * k, x + 3 * k, y + 1 * k)
  g.setColor(c2)
  g.setLineWidth(1.2)
  g.line(x - 7 * k, y + 8 * k, x + 4 * k, y - 6 * k)
  g.setLineWidth(1)
end
GLYPH.roulette = function(g, x, y, k)
  g.setColor(1, 0.8, 0.3); g.circle("fill", x, y, 7 * k)
  g.setColor(0.6, 0.42, 0.12); g.circle("line", x, y, 5 * k)
  g.setColor(0.45, 0.3, 0.08); star5(g, x, y, 3.5 * k)
end
GLYPH.echo = function(g, x, y, k)
  g.setLineWidth(2.2)
  g.setColor(0.55, 0.8, 1, 0.55); g.line(x - 4 * k, y + 7 * k, x + 7 * k, y - 6 * k)
  g.setColor(0.9, 0.95, 1); g.line(x - 7 * k, y + 5 * k, x + 4 * k, y - 8 * k)
  g.setColor(D.brass); g.line(x - 7 * k, y + 1 * k, x - 2 * k, y + 6 * k)
  g.setLineWidth(1)
end
GLYPH.arc = function(g, x, y, k)
  g.setColor(1, 0.92, 0.35)
  g.polygon("fill", x + 2 * k, y - 8 * k, x - 4 * k, y + 1 * k, x, y + 1 * k, x - 2 * k, y + 8 * k, x + 4 * k, y - 1 * k, x, y - 1 * k)
end
GLYPH.thermal = function(g, x, y, k)
  g.setColor(1, 0.45, 0.1); g.polygon("fill", x - 5 * k, y + 6 * k, x - 4 * k, y - 1 * k, x, y - 8 * k, x + 4 * k, y - 1 * k, x + 5 * k, y + 6 * k)
  g.setColor(1, 0.85, 0.35); g.polygon("fill", x - 2.5 * k, y + 6 * k, x, y - 2 * k, x + 2.5 * k, y + 6 * k)
end
GLYPH.execute = function(g, x, y, k)
  g.setColor(0.55, 0.38, 0.22); g.setLineWidth(2); g.line(x - 5 * k, y + 8 * k, x + 3 * k, y - 7 * k)
  g.setColor(0.85, 0.85, 0.95); g.setLineWidth(2.5)
  g.arc("line", "open", x - 2 * k, y - 4 * k, 6 * k, -pi * 0.95, -pi * 0.2)
  g.setLineWidth(1)
end
GLYPH.mines = function(g, x, y, k)
  g.setColor(0.8, 0.55, 1); g.setLineWidth(1.5)
  g.circle("line", x, y, 7 * k)
  g.polygon("line", x, y - 5 * k, x + 4 * k, y, x, y + 5 * k, x - 4 * k, y)
  g.setLineWidth(1)
end
GLYPH.capacitor = function(g, x, y, k)
  g.setColor(0.5, 0.55, 0.7); g.polygon("fill", x - 6 * k, y - 6 * k, x + 6 * k, y - 6 * k, x + 6 * k, y + 1 * k, x, y + 8 * k, x - 6 * k, y + 1 * k)
  g.setColor(1, 0.92, 0.35); g.polygon("fill", x + 1 * k, y - 5 * k, x - 3 * k, y + 1 * k, x, y + 1 * k, x - 1 * k, y + 6 * k, x + 3 * k, y - 1 * k, x, y - 1 * k)
end
GLYPH.overpress = function(g, x, y, k)
  g.setColor(0.7, 1, 0.92); g.setLineWidth(1.8)
  g.arc("line", "open", x - 1 * k, y - 2 * k, 5 * k, pi * 0.9, pi * 2.2)
  g.line(x - 7 * k, y + 2 * k, x + 6 * k, y + 2 * k)
  g.line(x - 5 * k, y + 5.5 * k, x + 3 * k, y + 5.5 * k)
  g.setLineWidth(1)
end
GLYPH.momentum = function(g, x, y, k) feather(g, x, y, k, {0.92, 0.95, 1}, {0.55, 0.7, 0.85}) end
GLYPH.dynamo = function(g, x, y, k)
  g.setColor(0.6, 0.5, 0.3); g.rectangle("fill", x - 4 * k, y - 8 * k, 8 * k, 2 * k)
  g.rectangle("fill", x - 5 * k, y + 5 * k, 10 * k, 2 * k)
  g.setColor(0.25, 0.22, 0.2); g.rectangle("line", x - 4 * k, y - 6 * k, 8 * k, 11 * k)
  g.setColor(0.5, 0.85, 1); g.ellipse("fill", x, y, 2.5 * k, 4 * k)
end
GLYPH.deadman = function(g, x, y, k)
  g.setColor(D.brass); g.setLineWidth(1.2); g.line(x - 5 * k, y - 8 * k, x, y - 3 * k, x + 5 * k, y - 8 * k); g.setLineWidth(1)
  g.setColor(0.85, 0.15, 0.2); g.polygon("fill", x, y - 3 * k, x + 5 * k, y + 2 * k, x, y + 8 * k, x - 5 * k, y + 2 * k)
  g.setColor(1, 0.6, 0.6); g.circle("fill", x - 1.5 * k, y + 1 * k, 1.2 * k)
end
GLYPH.spin = function(g, x, y, k)
  g.setColor(0.8, 0.95, 1); g.setLineWidth(1.8)
  local px, py = x, y
  for i = 1, 14 do
    local a = i * 0.55
    local r = i * 0.55 * k
    local nx, ny = x + cos(a) * r, y + sin(a) * r
    g.line(px, py, nx, ny); px, py = nx, ny
  end
  g.setLineWidth(1)
end
GLYPH.heart = function(g, x, y, k) feather(g, x, y, k, {1, 0.45, 0.15}, {1, 0.85, 0.3}) end
GLYPH.deflect = function(g, x, y, k)
  g.setColor(0.75, 0.8, 0.9); g.circle("fill", x, y, 7 * k)
  g.setColor(0.45, 0.5, 0.6); g.circle("line", x, y, 5 * k)
  g.setColor(1, 1, 1); g.polygon("fill", x - 4 * k, y - 1 * k, x - 1 * k, y - 4 * k, x, y - 3 * k, x - 3 * k, y)
end
GLYPH.vampire = function(g, x, y, k)
  g.setColor(0.95, 0.93, 0.88)
  g.polygon("fill", x - 5 * k, y - 5 * k, x - 1 * k, y - 5 * k, x - 3 * k, y + 5 * k)
  g.polygon("fill", x + 1 * k, y - 5 * k, x + 5 * k, y - 5 * k, x + 3 * k, y + 5 * k)
  g.setColor(0.9, 0.1, 0.15); g.circle("fill", x + 3 * k, y + 7 * k, 1.5 * k)
end
GLYPH.frost = function(g, x, y, k)
  g.setColor(0.75, 0.95, 1); g.setLineWidth(1.5)
  for i = 0, 2 do
    local a = i * pi / 3
    g.line(x - cos(a) * 7 * k, y - sin(a) * 7 * k, x + cos(a) * 7 * k, y + sin(a) * 7 * k)
  end
  g.setLineWidth(1)
  g.circle("fill", x, y, 1.6 * k)
end
GLYPH.thorns = function(g, x, y, k)
  g.setColor(0.4, 0.7, 0.3); g.setLineWidth(1.8); g.circle("line", x, y, 5 * k); g.setLineWidth(1)
  for i = 0, 5 do
    local a = i * pi / 3
    g.polygon("fill", x + cos(a - 0.3) * 5 * k, y + sin(a - 0.3) * 5 * k, x + cos(a) * 8.5 * k, y + sin(a) * 8.5 * k, x + cos(a + 0.3) * 5 * k, y + sin(a + 0.3) * 5 * k)
  end
end
GLYPH.hawk = function(g, x, y, k)
  g.setColor(0.7, 0.92, 1)
  g.polygon("fill", x - 8 * k, y - 2 * k, x, y + 2 * k, x + 8 * k, y - 2 * k, x + 2 * k, y + 4 * k, x, y + 7 * k, x - 2 * k, y + 4 * k)
  g.circle("fill", x, y - 1 * k, 2.2 * k)
end
GLYPH.starfall = function(g, x, y, k)
  g.setColor(1, 0.85, 0.4, 0.6); g.setLineWidth(2); g.line(x - 7 * k, y - 7 * k, x - 1 * k, y - 1 * k); g.setLineWidth(1)
  g.setColor(1, 0.95, 0.6); star5(g, x + 2 * k, y + 2 * k, 5.5 * k)
end
GLYPH.bloodpact = function(g, x, y, k)
  g.setColor(0.85, 0.1, 0.15)
  g.circle("fill", x, y + 2.5 * k, 5 * k)
  g.polygon("fill", x - 4.6 * k, y + 1 * k, x, y - 8 * k, x + 4.6 * k, y + 1 * k)
  g.setColor(1, 0.6, 0.6); g.circle("fill", x - 2 * k, y + 1 * k, 1.3 * k)
end
GLYPH.battery = function(g, x, y, k)
  g.setColor(0.65, 0.45, 1); g.polygon("fill", x, y - 8 * k, x + 5 * k, y - 2 * k, x + 3 * k, y + 7 * k, x - 3 * k, y + 7 * k, x - 5 * k, y - 2 * k)
  g.setColor(0.9, 0.85, 1); g.polygon("fill", x, y - 6 * k, x + 2 * k, y - 2 * k, x, y + 5 * k, x - 2 * k, y - 2 * k)
end
GLYPH.midas = function(g, x, y, k)
  for i = 0, 2 do
    g.setColor(0.65, 0.48, 0.15); g.ellipse("fill", x, y + 5 * k - i * 4 * k + 1, 6 * k, 2.4 * k)
    g.setColor(1, 0.82, 0.32); g.ellipse("fill", x, y + 5 * k - i * 4 * k, 6 * k, 2.4 * k)
  end
end
GLYPH.cloud = function(g, x, y, k)
  g.setColor(0.95, 0.97, 1)
  g.circle("fill", x - 3.5 * k, y + 1 * k, 3.5 * k); g.circle("fill", x + 3.5 * k, y + 1 * k, 3.5 * k); g.circle("fill", x, y - 2 * k, 4.5 * k)
  g.rectangle("fill", x - 3.5 * k, y + 1 * k, 7 * k, 3.5 * k)
  g.setColor(0.5, 0.65, 0.85); g.setLineWidth(1.2)
  g.line(x - 4 * k, y + 7 * k, x - 6 * k, y + 9 * k); g.line(x + 2 * k, y + 7 * k, x, y + 9 * k); g.setLineWidth(1)
end
-- blessings
GLYPH.vigor = function(g, x, y, k)
  g.setColor(0.95, 0.25, 0.3)
  g.circle("fill", x - 3 * k, y - 2 * k, 3.6 * k); g.circle("fill", x + 3 * k, y - 2 * k, 3.6 * k)
  g.polygon("fill", x - 6.4 * k, y - 0.5 * k, x + 6.4 * k, y - 0.5 * k, x, y + 7 * k)
end
GLYPH.might = function(g, x, y, k)
  g.setColor(0.9, 0.92, 0.98); g.setLineWidth(2.5); g.line(x, y - 8 * k, x, y + 3 * k)
  g.setColor(D.brass); g.line(x - 5 * k, y + 3 * k, x + 5 * k, y + 3 * k); g.line(x, y + 3 * k, x, y + 7 * k)
  g.setLineWidth(1)
end
GLYPH.fortune = GLYPH.midas
GLYPH.haste = function(g, x, y, k)
  g.setColor(D.brass); g.rectangle("fill", x - 5 * k, y - 8 * k, 10 * k, 2 * k); g.rectangle("fill", x - 5 * k, y + 6 * k, 10 * k, 2 * k)
  g.setColor(0.8, 0.9, 1); g.polygon("fill", x - 4 * k, y - 6 * k, x + 4 * k, y - 6 * k, x, y, x + 4 * k, y + 6 * k, x - 4 * k, y + 6 * k, x, y)
  g.setColor(1, 0.85, 0.4); g.polygon("fill", x - 2 * k, y + 6 * k, x + 2 * k, y + 6 * k, x, y + 2 * k)
end
GLYPH.reach = function(g, x, y, k)
  g.setColor(0.8, 0.95, 1); g.setLineWidth(1.8)
  g.line(x - 7 * k, y, x + 7 * k, y)
  g.line(x + 7 * k, y, x + 3.5 * k, y - 3.5 * k); g.line(x + 7 * k, y, x + 3.5 * k, y + 3.5 * k)
  g.line(x - 7 * k, y, x - 3.5 * k, y - 3.5 * k); g.line(x - 7 * k, y, x - 3.5 * k, y + 3.5 * k)
  g.setLineWidth(1)
end

local function relicIcon(g, x, y, t, s, id)
  s = s or 1
  local boon = id and D.boonById[id]
  g.setColor(0.13, 0.11, 0.2)
  g.circle("fill", x, y, 11 * s)
  g.setColor(boon and {0.6, 0.85, 1} or BRASS)
  g.setLineWidth(2)
  g.circle("line", x, y, 11 * s)
  g.setLineWidth(1)
  local glyph = id and GLYPH[id]
  if glyph then
    glyph(g, x, y, s * 0.95)
  else
    -- a generic gem (an offer still to be revealed, e.g. above a shrine)
    for k = 0, 3 do
      local a = k * pi / 2 + t * 0.6
      local ax, ay = x + cos(a) * 13 * s, y + sin(a) * 13 * s
      g.setColor(BRASS)
      g.polygon("fill", ax, ay - 3, ax + 3, ay, ax, ay + 3, ax - 3, ay)
    end
    g.setColor(0.6, 0.45, 1, 0.75 + 0.25 * sin(t * 5))
    g.polygon("fill", x, y - 6 * s, x + 4.5 * s, y, x, y + 6 * s, x - 4.5 * s, y)
    g.setColor(1, 1, 1, 0.8)
    g.circle("fill", x - 1.2 * s, y - 2 * s, 1.2 * s)
  end
end
Game.relicIcon = relicIcon

function Game:drawShrinesAndPickups()
  local g = love.graphics
  local L = self.level
  local x0, x1 = self.cam.x - 60, self.cam.x + SW + 60
  local t = self.time
  for _, s in ipairs(L.shrines) do
    if s.x > x0 and s.x < x1 then
      local used = self.usedShrines[s.id]
      -- shrine of the old gods: a stone altar under a runed menhir
      g.setColor(0.4, 0.4, 0.45)
      g.polygon("fill", s.x - 16, s.y - 30, s.x - 12, s.y - 96, s.x, s.y - 106, s.x + 12, s.y - 96, s.x + 16, s.y - 30)
      g.setColor(0.32, 0.32, 0.37)
      g.polygon("fill", s.x - 16, s.y - 30, s.x - 12, s.y - 96, s.x - 6, s.y - 100, s.x - 8, s.y - 30)
      local glow = used and 0.25 or (0.6 + 0.35 * sin(t * 2.5))
      g.setColor(0.5, 0.85, 1, glow)
      g.setLineWidth(2)
      g.line(s.x - 5, s.y - 88, s.x + 5, s.y - 78, s.x - 5, s.y - 68, s.x + 5, s.y - 58)
      g.circle("line", s.x, s.y - 46, 5)
      g.setLineWidth(1)
      g.setColor(0.46, 0.45, 0.5)
      g.rectangle("fill", s.x - 34, s.y - 30, 68, 12, 3, 3)
      g.setColor(0.36, 0.35, 0.4)
      g.rectangle("fill", s.x - 28, s.y - 18, 56, 18)
      g.setColor(0.3, 0.5, 0.25)
      g.rectangle("fill", s.x - 34, s.y - 31, 20, 3)
      if not used then
        for _, cx2 in ipairs({s.x - 26, s.x + 26}) do candle(g, cx2, s.y - 40, t, 0.8) end
        g.setBlendMode("add")
        g.setColor(0.04, 0.03, 0.12)
        g.circle("fill", s.x, s.y - 56, 40)
        g.setBlendMode("alpha")
        relicIcon(g, s.x, s.y - 128 + sin(t * 3) * 3, t, 0.85)
      end
    end
  end
  local me = self.me
  for _, s in ipairs(L.shops) do
    if s.x > x0 and s.x < x1 then self:drawStall(s) end
  end
  for _, pk in ipairs(L.pickups) do
    if not pk.taken and pk.x > x0 and pk.x < x1 then
      local bob = sin(t * 3 + pk.id) * 4
      local x, y = pk.x, pk.y + bob
      local label
      if pk.kind == "weapon" then
        g.setBlendMode("add")
        g.setColor(0.12, 0.08, 0.03)
        g.circle("fill", x, y, 22)
        g.setBlendMode("alpha")
        local w = D.weapons[pk.item]
        Player.drawWeapon(pk.item, x - cos(-1.2) * w.len * 0.45, y - sin(-1.2) * w.len * 0.45, -1.2, 0)
        label = w.name
      elseif pk.kind == "skill" then
        canister(g, x, y, t)
        label = "Spell: " .. D.skills[pk.item].name
      elseif pk.kind == "relic" then
        relicIcon(g, x, y, t, 1.1, pk.item)
        label = D.relicById[pk.item] and D.relicById[pk.item].name
      elseif pk.kind == "gold" then
        -- a little heap of gold coins
        for k, o in ipairs({{-6, 4}, {5, 4}, {0, 0}, {-2, -4}}) do
          g.setColor(0.7, 0.52, 0.18)
          g.ellipse("fill", x + o[1], y + o[2] + 1.5, 6, 3)
          g.setColor(BRASS)
          g.ellipse("fill", x + o[1], y + o[2], 6, 3)
        end
        g.setColor(1, 0.97, 0.75, 0.6 + 0.4 * sin(t * 6 + pk.id))
        g.circle("fill", x + 3, y - 5, 1.3)
      else
        -- a red healing potion
        g.setColor(0.86, 0.16, 0.22)
        g.circle("fill", x, y + 2, 7)
        g.setColor(0.7, 0.85, 0.95, 0.6)
        g.rectangle("fill", x - 2.5, y - 10, 5, 7)
        g.setColor(0.5, 0.35, 0.2)
        g.rectangle("fill", x - 3, y - 12, 6, 3)
        g.setColor(1, 1, 1, 0.7)
        g.circle("fill", x - 2.5, y, 1.6)
      end
      if label and U.dist(me:cx(), me:cy(), x, y) < 150 then
        g.setFont(Fonts.tiny)
        local tw = Fonts.tiny:getWidth(label) + 18
        panel(x - tw / 2, y - 50, tw, 24, 0.9)
        g.setColor(PAPER)
        g.printf(label, x - 110, y - 46, 220, "center")
      end
    end
  end
end

-- the Gloom: a tide of violet-black shadow with grasping tendrils and hungry eyes
function Game:drawDarkness()
  local g = love.graphics
  local dx, camx = self.darkX, self.cam.x
  if dx < camx - 60 then return end
  local t = self.time
  local top, bot = self.cam.y - 20, self.cam.y + SH + 20
  for i = 1, 5 do
    g.setColor(0.1, 0.03, 0.14, 0.15)
    g.rectangle("fill", dx - 40, top, 40 + i * 26, bot - top)
  end
  g.setColor(0.03, 0.01, 0.05, 1)
  g.rectangle("fill", camx - 100, top, math.max(0, dx - 30 - (camx - 100)), bot - top)
  local step = 24
  for y = top, bot, step do
    local o1 = sin(y * 0.031 + t * 2.1) * 18 + sin(y * 0.083 - t * 3.3) * 10
    local y2 = y + step
    local o2 = sin(y2 * 0.031 + t * 2.1) * 18 + sin(y2 * 0.083 - t * 3.3) * 10
    g.polygon("fill", dx - 31, y, dx + o1, y, dx + o2, y2, dx - 31, y2)
  end
  -- grasping tendrils
  g.setLineWidth(4)
  for i = 1, 7 do
    local by = top + (i / 8) * (bot - top)
    local reach = 40 + 30 * (0.5 + 0.5 * sin(t * 1.4 + i * 2))
    local px, py = dx, by
    for k = 1, 6 do
      local u = k / 6
      local nx = dx + reach * u
      local ny = by + sin(t * 3 + i + u * 5) * 14 * u
      g.setColor(0.05, 0.01, 0.08, 1 - u * 0.4)
      g.setLineWidth(5 - u * 4)
      g.line(px, py, nx, ny)
      px, py = nx, ny
    end
  end
  g.setLineWidth(1)
  -- billows
  for i = 1, 10 do
    local yy = top + (i / 11) * (bot - top) + sin(t + i) * 16
    g.setColor(0.06, 0.02, 0.09, 0.9)
    g.circle("fill", dx + sin(t * 1.3 + i * 2) * 16, yy, 22 + sin(t * 2 + i) * 6)
  end
  -- violet motes
  for i = 1, 14 do
    local k = (t * 0.35 + i * 0.137) % 1
    local ex = dx + 10 + k * 90 + sin(i * 4.1 + t) * 10
    local ey = top + ((i * 97) % (bot - top)) - k * 80
    g.setColor(0.75, 0.45, 1, (1 - k) * 0.8)
    g.circle("fill", ex, ey, 1.6)
  end
  -- eyes of whatever stirs in the shadow
  for i = 1, 6 do
    local ex = dx - 90 - ((i * 137) % 280)
    local ey = top + 90 + ((i * 211) % 520)
    if sin(t * 0.8 + i * 3) > -0.85 and ex > camx then
      g.setColor(0.8, 0.5, 1, 0.9)
      g.ellipse("fill", ex, ey, 4, 2.5)
      g.ellipse("fill", ex + 16, ey, 4, 2.5)
    end
  end
end

------------------------------------------------------------------------------ frame
local function lightning(g, pts, seed, time)
  for i = 1, #pts - 3, 2 do
    local x1, y1, x2, y2 = pts[1], pts[2], pts[i + 2], pts[i + 3]
    local prevx, prevy = x1, y1
    local n = 7
    for k = 1, n do
      local u = k / n
      local jx = (k < n) and (sin(seed + k * 12.9 + time * 40) * 10) or 0
      local jy = (k < n) and (cos(seed + k * 7.3 + time * 37) * 10) or 0
      local nx, ny = U.lerp(x1, x2, u) + jx, U.lerp(y1, y2, u) + jy
      g.line(prevx, prevy, nx, ny)
      prevx, prevy = nx, ny
    end
  end
end

function Game:draw()
  local g = love.graphics
  self:drawBackground()
  g.push()
  local sh = self.cam.shake
  local ox, oy = (love.math.random() - 0.5) * sh, (love.math.random() - 0.5) * sh
  g.translate(-floor(self.cam.x + ox), -floor(self.cam.y + oy))

  self:drawLevel()
  self:drawMoversAndProps()
  self:drawShrinesAndPickups()
  for _, e in ipairs(self.enemies) do if e.tele and not e.tele.hide then drawTele(e.tele, self.time) end end
  if self.boss then for _, t in ipairs(self.boss.teles or {}) do drawTele(t, self.time) end end
  for _, e in ipairs(self.enemies) do E.draw(e, self.time) end
  if self.boss then self.boss:draw(self, self.time) end
  for _, p in ipairs(self.playerList) do if not p.isLocal then p:draw(self) end end
  self.me:draw(self)

  for _, b in ipairs(self.bullets) do
    local bd = D.bolts[b.w]
    local ga = b.ghost and 0.55 or 1
    if bd.wave then
      -- a crescent of wind
      local a = U.atan2(b.vy, b.vx)
      g.setColor(0.75, 1, 0.9, math.min(1, b.life * 4) * 0.8)
      g.setLineWidth(4)
      g.arc("line", "open", b.x - cos(a) * 10, b.y - sin(a) * 10, 22, a - 1, a + 1)
      g.setColor(1, 1, 1, math.min(1, b.life * 4))
      g.setLineWidth(1.5)
      g.arc("line", "open", b.x - cos(a) * 14, b.y - sin(a) * 14, 18, a - 0.8, a + 0.8)
      g.setLineWidth(1)
    elseif bd.mine then
      -- a rune trap glyph on the ground
      local armed = not b.arm
      local pulse = armed and (0.55 + 0.45 * sin(self.time * 6)) or 0.3
      g.setColor(0.75, 0.5, 1, pulse * 0.25)
      g.ellipse("fill", b.x, b.y + 5, 14, 5)
      g.setColor(0.8, 0.55, 1, pulse)
      g.setLineWidth(1.5)
      g.ellipse("line", b.x, b.y + 5, 13, 4.5)
      g.line(b.x - 6, b.y + 5, b.x, b.y + 2, b.x + 6, b.y + 5, b.x, b.y + 8, b.x - 6, b.y + 5)
      g.setLineWidth(1)
    elseif bd.shock then
      -- drawn by its explosion ring
    elseif bd.star then
      local a = U.atan2(b.vy, b.vx)
      for k = 1, 6 do
        g.setColor(1, 0.9, 0.5, 0.5 - k * 0.07)
        g.circle("fill", b.x - cos(a) * k * 10, b.y - sin(a) * k * 10, b.size * (1 - k * 0.12))
      end
      g.setBlendMode("add")
      g.setColor(0.35, 0.3, 0.12)
      g.circle("fill", b.x, b.y, b.size * 3)
      g.setBlendMode("alpha")
      g.setColor(1, 0.97, 0.75)
      local pts = {}
      for k = 0, 9 do
        local aa = self.time * 6 + k * pi / 5
        local rr = (k % 2 == 0) and b.size * 1.3 or b.size * 0.55
        pts[#pts + 1], pts[#pts + 2] = b.x + cos(aa) * rr, b.y + sin(aa) * rr
      end
      g.polygon("fill", pts)
    elseif bd.arrow then
      local a = U.atan2(b.vy, b.vx)
      local ca, sa = cos(a), sin(a)
      g.setColor(0.55, 0.4, 0.24, ga)
      g.setLineWidth(2)
      g.line(b.x - ca * 22, b.y - sa * 22, b.x, b.y)
      g.setLineWidth(1)
      g.setColor(0.85, 0.86, 0.9, ga)
      g.polygon("fill", b.x + ca * 6, b.y + sa * 6, b.x - sa * 3, b.y + ca * 3, b.x + sa * 3, b.y - ca * 3)
      g.setColor(0.9, 0.3, 0.25, ga)
      g.polygon("fill", b.x - ca * 22, b.y - sa * 22, b.x - ca * 16 - sa * 4, b.y - sa * 16 + ca * 4, b.x - ca * 16, b.y - sa * 16)
      g.polygon("fill", b.x - ca * 22, b.y - sa * 22, b.x - ca * 16 + sa * 4, b.y - sa * 16 - ca * 4, b.x - ca * 16, b.y - sa * 16)
    elseif bd.fire then
      local r = b.size
      g.setBlendMode("add")
      g.setColor(0.4 * ga, 0.15 * ga, 0.02 * ga)
      g.circle("fill", b.x, b.y, r * 2.6)
      g.setBlendMode("alpha")
      for k = 1, 4 do
        g.setColor(1, 0.4 + k * 0.1, 0.1, (0.7 - k * 0.15) * ga)
        g.circle("fill", b.x - b.vx * 0.012 * k, b.y - b.vy * 0.012 * k, r * (1 - k * 0.18))
      end
      g.setColor(1, 0.75, 0.25, ga)
      g.circle("fill", b.x, b.y, r)
      g.setColor(1, 0.97, 0.8, ga)
      g.circle("fill", b.x, b.y, r * 0.45)
    else
      g.setColor(bd.color[1], bd.color[2], bd.color[3], ga)
      if bd.trail then
        g.setLineWidth(3)
        g.line(b.x - b.vx * 0.02, b.y - b.vy * 0.02, b.x, b.y)
        g.setLineWidth(1)
      end
      g.circle("fill", b.x, b.y, b.size)
    end
  end
  for _, s in ipairs(self.eshots) do
    if s.g then
      -- an alchemist's flask or catapult stone, tumbling
      local spin = self.time * 10 + s.x * 0.05
      g.setColor(0.35, 0.75, 0.3)
      g.circle("fill", s.x, s.y, s.r)
      g.setColor(0.55, 0.4, 0.25)
      g.rectangle("fill", s.x + cos(spin) * s.r - 2, s.y + sin(spin) * s.r - 2, 4, 4)
      g.setColor(1, 1, 1, 0.6)
      g.circle("fill", s.x - s.r * 0.3, s.y - s.r * 0.3, s.r * 0.25)
    else
      -- a black-fletched goblin arrow / hex bolt with a red glow
      local sp = math.sqrt((s.vx or 0) ^ 2 + (s.vy or 0) ^ 2)
      local nx, ny = sp > 0 and s.vx / sp or 0, sp > 0 and s.vy / sp or 0
      g.setColor(0.9, 0.12, 0.08, 0.35)
      g.circle("fill", s.x, s.y, s.r + 4)
      g.setColor(0.25, 0.18, 0.14)
      g.setLineWidth(2)
      g.line(s.x - nx * 18, s.y - ny * 18, s.x, s.y)
      g.setLineWidth(1)
      g.setColor(1, 0.35, 0.2)
      g.polygon("fill", s.x + nx * (s.r + 3), s.y + ny * (s.r + 3), s.x - ny * s.r, s.y + nx * s.r, s.x + ny * s.r, s.y - nx * s.r)
      g.setColor(1, 0.85, 0.6)
      g.circle("fill", s.x, s.y, s.r * 0.4)
    end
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
    elseif f.k == "coin" then
      local sq = math.abs(sin(self.time * 12 + f.x))
      g.setColor(0.5, 0.36, 0.14)
      g.ellipse("fill", f.x, f.y + 1, 5 * sq + 1, 5)
      g.setColor(BRASS)
      g.ellipse("fill", f.x, f.y, 4.5 * sq + 0.8, 4.5)
    elseif f.k == "rect" then
      g.setColor(f.c[1], f.c[2], f.c[3], a * 0.8)
      g.rectangle("fill", f.x, f.y, f.w, f.h)
    elseif f.k == "arc" then
      g.setColor(0.55, 0.85, 1, a)
      g.setLineWidth(3)
      lightning(g, f.p, f.seed, self.time)
      g.setColor(1, 1, 1, a)
      g.setLineWidth(1)
      lightning(g, f.p, f.seed, self.time)
    elseif f.k == "ghost" then
      local w = D.weapons[f.wid] or D.weapons.spada
      local arc = w.arc
      g.setColor(0.6, 0.9, 1, a * 0.6)
      g.setLineWidth(5)
      g.arc("line", "open", f.x, f.y, w.reach * 0.85, f.a - arc / 2, f.a + arc / 2)
      g.setLineWidth(1)
    elseif f.k == "text" then
      g.setFont(f.small and Fonts.tiny or Fonts.small)
      g.setColor(0, 0, 0, a * 0.8)
      g.printf(f.text, f.x - 99, f.y + 1, 200, "center")
      g.setColor(f.c[1], f.c[2], f.c[3], a)
      g.printf(f.text, f.x - 100, f.y, 200, "center")
    end
  end
  if self.debugBoxes then
    for _, e in ipairs(self.enemies) do E.drawBoxes(e) end
    for _, p in ipairs(self.playerList) do
      g.setColor(0.3, 0.6, 1, 0.9)
      g.rectangle("line", p.x, p.y, p.w, p.h)
    end
    if self.boss and self.boss.hitCircles then
      g.setColor(0.2, 1, 0.4, 0.9)
      for _, c in ipairs(self.boss:hitCircles()) do g.circle("line", c[1], c[2], c[3]) end
    end
  end
  self:drawDarkness()
  g.pop()

  if self.flashT then
    g.setColor(1, 0.95, 0.8, self.flashT * 1.6)
    g.rectangle("fill", 0, 0, SW, SH)
  end
  -- a soft storybook vignette
  for i = 0, 5 do
    g.setColor(0, 0, 0, self.level.st.interior and 0.08 or 0.04)
    g.rectangle("fill", 0, 0, SW, 40 - i * 6)
    g.rectangle("fill", 0, SH - 40 + i * 6, SW, 40)
  end
  self:drawHUD()
  if self.fadeIn then
    g.setColor(0.01, 0.01, 0.01, U.clamp(self.fadeIn, 0, 1))
    g.rectangle("fill", 0, 0, SW, SH)
  end
end

------------------------------------------------------------------------------ HUD
local function bar(g, x, y, w, h, k, col, back)
  g.setColor(back or {0.08, 0.08, 0.09})
  g.rectangle("fill", x, y, w, h, 2, 2)
  g.setColor(col)
  g.rectangle("fill", x, y, w * U.clamp(k, 0, 1), h, 2, 2)
  g.setColor(1, 1, 1, 0.12)
  g.rectangle("fill", x, y, w * U.clamp(k, 0, 1), h * 0.4, 2, 2)
  g.setColor(0, 0, 0, 0.6)
  for tx = x + 20, x + w - 4, 20 do g.rectangle("fill", tx, y, 1, h) end
end

-- a round portrait: the hero's hooded face in their cloak colour, a gold frame and their P-number
local function drawPortrait(g, x, y, r, q, time)
  local c = q.color
  g.setColor(0.1, 0.09, 0.18)
  g.circle("fill", x, y, r)
  g.setColor(c[1] * 0.35, c[2] * 0.35, c[3] * 0.35)
  g.circle("fill", x, y + r * 0.3, r * 0.75)
  local k = r / 31
  local alive = q.alive ~= false
  -- shoulders and hood
  g.setColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, alive and 1 or 0.4)
  g.arc("fill", "pie", x, y + r * 0.95, r * 0.8, math.pi, 2 * math.pi)
  g.polygon("fill", x - 15 * k, y + 4 * k, x - 13 * k, y - 12 * k, x, y - 22 * k, x + 13 * k, y - 12 * k, x + 15 * k, y + 4 * k, x + 9 * k, y + 14 * k, x - 9 * k, y + 14 * k)
  g.setColor(0.9, 0.75, 0.6, alive and 1 or 0.4)
  g.ellipse("fill", x, y + 1 * k, 9 * k, 10 * k)
  g.setColor(0.1, 0.08, 0.06, alive and 1 or 0.4)
  g.circle("fill", x - 3.5 * k, y, 1.5 * k)
  g.circle("fill", x + 3.5 * k, y, 1.5 * k)
  g.setColor(c[1] * 0.6, c[2] * 0.6, c[3] * 0.6, alive and 1 or 0.4)
  g.arc("fill", "pie", x, y - 2 * k, 10 * k, math.pi, 2 * math.pi)
  -- frame, flashing red when hurt
  local hurt = (q.hurt or 0) > 0
  g.setLineWidth(3)
  g.setColor(hurt and {1, 0.3, 0.25} or BRASS)
  g.circle("line", x, y, r)
  g.setLineWidth(1)
  if r > 20 then
    local bx, by = x + r * 0.62, y + r * 0.62
    g.setColor(0.05, 0.04, 0.1)
    g.circle("fill", bx, by, 11)
    g.setColor(math.min(1, c[1] + 0.35), math.min(1, c[2] + 0.35), math.min(1, c[3] + 0.35))
    g.setLineWidth(2)
    g.circle("line", bx, by, 11)
    g.setLineWidth(1)
    g.setFont(Fonts.tiny)
    g.setColor(1, 1, 1)
    g.printf("P" .. q.id, bx - 15, by - 9, 30, "center")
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
      g.setColor(0.05, 0.01, 0.08, k * 0.11 * (8 - i))
      g.rectangle("fill", i * 18, 0, 18, SH)
    end
  end

  -- bottom-left: portrait, health bar, spell bar, gold and weapon
  local px0, py0, pw, ph = 14, SH - 98, 380, 84
  panel(px0, py0, pw, ph)
  drawPortrait(g, px0 + 44, py0 + ph / 2, 31, p, self.time)
  local bx0, bw0 = px0 + 86, pw - 100
  bar(g, bx0, py0 + 14, bw0, 18, p.hp / p.maxHp, D.signal, {0.12, 0.05, 0.08})
  if p.barrier then
    g.setColor(D.teal)
    g.rectangle("line", bx0 - 2, py0 + 12, bw0 + 4, 22, 3, 3)
  end
  g.setFont(Fonts.tiny)
  g.setColor(PAPER)
  g.print(string.format("%d / %d", math.ceil(p.hp), p.maxHp), bx0 + 6, py0 + 14)
  local sk = D.skills[p.skill]
  local maxCd = sk.cd * p.stats.cd
  local sReady = p.skillCd <= 0
  local sLabel = "E " .. sk.name
  local lw = Fonts.tiny:getWidth(sLabel) + 10
  bar(g, bx0, py0 + 38, bw0 - lw, 10, 1 - p.skillCd / maxCd, sReady and {0.55, 0.42, 1} or {0.36, 0.28, 0.66}, {0.07, 0.06, 0.12})
  g.setColor(sReady and {0.85, 0.75, 1} or {0.6, 0.58, 0.68})
  g.printf(sLabel, bx0, py0 + 33, bw0, "right")
  -- gold
  g.setColor(BRASS)
  g.circle("fill", bx0 + 8, py0 + 66, 7)
  g.setColor(0.55, 0.4, 0.15)
  g.circle("line", bx0 + 8, py0 + 66, 4.5)
  g.setFont(Fonts.small)
  g.setColor(PAPER)
  g.print(tostring(p.coins), bx0 + 20, py0 + 54)
  -- weapon and combo pips
  local w = D.weapons[p.weapon]
  g.setFont(Fonts.tiny)
  g.setColor(0.85, 0.82, 0.74)
  local pipW = w.combo * 12
  g.printf(w.name, bx0, py0 + 57, bw0 - pipW - 8, "right")
  for i = 1, w.combo do
    local lit = p.comboTimer > 0 and i <= p.comboIdx
    g.setColor(lit and D.sodium or {0.42, 0.4, 0.5})
    local qx, qy = bx0 + bw0 - pipW + (i - 1) * 12 + 4, py0 + 66
    g.polygon(lit and "fill" or "line", qx, qy - 4, qx + 4, qy, qx, qy + 4, qx - 4, qy)
  end

  -- relics: icons in a panel beside the health plate; hover one to read what it does
  local hoverRelic
  if #p.relicList > 0 or (p.blessings or 0) > 0 then
    local n = #p.relicList
    local step, size = 30, 0.95
    local rx0 = px0 + pw + 10
    local perRow = math.floor((SW - rx0 - 70) / step)
    local rows = math.max(1, math.ceil(n / perRow))
    local rw = 14 + math.min(n, perRow) * step + ((p.blessings or 0) > 0 and 46 or 0)
    local rh = 8 + rows * 30
    local ry0 = py0 + ph - rh
    panel(rx0, ry0, rw, rh, 0.9)
    local mx, my = love.mouse.getPosition()
    for i, id in ipairs(p.relicList) do
      local col = (i - 1) % perRow
      local row = math.floor((i - 1) / perRow)
      local x, y = rx0 + 22 + col * step, ry0 + 19 + row * 30
      local spent = (id == "heart" and p.heartUsed)
      relicIcon(g, x, y, self.time, size, id)
      if spent then
        g.setColor(0.05, 0.05, 0.08, 0.65)
        g.circle("fill", x, y, 11 * size)
      end
      local badge
      if id == "roulette" then badge = tostring(4 - p.swingCount % 4) end
      if id == "dynamo" then badge = p.barrier and "*" or tostring(p.killCharge) end
      if id == "hawk" then badge = nil end
      if badge then
        g.setFont(Fonts.tiny)
        g.setColor(0, 0, 0, 0.8)
        g.circle("fill", x + 9, y + 9, 7)
        g.setColor(PAPER)
        g.printf(badge, x + 2, y + 1, 14, "center")
      end
      if math.abs(mx - x) < 13 and math.abs(my - y) < 13 then hoverRelic = {id = id, x = x, y = ry0} end
    end
    if (p.blessings or 0) > 0 then
      local x, y = rx0 + 22 + math.min(n, perRow) * step + 6, ry0 + 19
      relicIcon(g, x, y, self.time, size, "vigor")
      g.setFont(Fonts.tiny)
      g.setColor(PAPER)
      g.print("x" .. p.blessings, x + 13, y - 8)
      if math.abs(mx - x) < 13 and math.abs(my - y) < 13 then hoverRelic = {boons = true, x = x, y = ry0} end
    end
  end
  if hoverRelic then
    local r = hoverRelic.boons and {name = "Blessings", desc = "Blessings taken once every relic was claimed: " .. (p.blessings or 0) .. "."}
      or D.relicById[hoverRelic.id]
    local tw = 300
    g.setFont(Fonts.tiny)
    local _, lines = Fonts.tiny:getWrap(r.desc, tw - 20)
    local th = 34 + #lines * Fonts.tiny:getHeight()
    local tx = U.clamp(hoverRelic.x - 20, 10, SW - tw - 10)
    local ty = hoverRelic.y - th - 6
    panel(tx, ty, tw, th, 0.97)
    g.setFont(Fonts.cinzel)
    g.setColor(D.sodium)
    g.print(r.name, tx + 12, ty + 6)
    g.setFont(Fonts.tiny)
    g.setColor(PAPER)
    g.printf(r.desc, tx + 12, ty + 30, tw - 24, "left")
  end

  -- co-op allies: small plates beside yours
  do
    local ax, ay = px0, py0 - 52
    for _, q in ipairs(self.playerList) do
      if q ~= p then
        panel(ax, ay, 150, 44, 0.9)
        drawPortrait(g, ax + 22, ay + 22, 15, q, self.time)
        bar(g, ax + 44, ay + 16, 96, 10, q.alive and q.hp / q.maxHp or 0, D.signal, {0.12, 0.05, 0.08})
        g.setFont(Fonts.tiny)
        g.setColor(q.alive and PAPER or {0.5, 0.5, 0.5})
        g.print(q.alive and ("P" .. q.id) or ("P" .. q.id .. " fallen"), ax + 46, ay + 26)
        ax = ax + 160
      end
    end
  end

  -- route map
  local bx, bw = SW / 2 - 250, 500
  local total = L.mapEnd
  panel(bx - 14, 10, bw + 28, 52, 0.95)
  g.setColor(0.35, 0.36, 0.38)
  g.rectangle("fill", bx, 23, bw, 4)
  g.setColor(0.08, 0.02, 0.12)
  g.rectangle("fill", bx, 19, bw * U.clamp(self.darkX / total, 0, 1), 12)
  g.setColor(D.teal)
  for _, s in ipairs(L.shrines) do
    local sx = bx + bw * s.x / total
    g.rectangle("fill", sx - 3, 18, 7, 13)
  end
  if L.arenaX then
    local ax, aw = bx + bw * L.arenaX / total, bw * (L.arenaEndX - L.arenaX) / total
    g.setColor(0.55, 0.1, 0.14)
    g.rectangle("fill", ax, 18, aw, 14, 2, 2)
    g.setColor(BRASS)
    g.rectangle("line", ax + 0.5, 18.5, aw - 1, 13, 2, 2)
  end
  g.setFont(Fonts.tiny)
  g.setColor(PAPER)
  local st = L.st
  g.printf(st.name:upper() .. "  ·  " .. st.title, bx - 14, 36, bw + 28, "center")
  for _, q in ipairs(self.playerList) do
    if q.alive then
      local qx = bx + bw * U.clamp(q:cx() / total, 0, 1)
      g.setColor(q.color)
      g.polygon("fill", qx, 30, qx - 6, 18, qx + 6, 18)
      g.setColor(0, 0, 0)
      g.polygon("line", qx, 30, qx - 6, 18, qx + 6, 18)
    end
  end

  if self.boss and self.boss.hp then
    local b = self.boss
    local w2 = 640
    panel(SW / 2 - w2 / 2 - 14, 70, w2 + 28, 58)
    bar(g, SW / 2 - w2 / 2, 106, w2, 12, b.hp / b.maxHp, b.phase == 2 and {1, 0.35, 0.1} or D.signal)
    g.setFont(Fonts.cinzel)
    g.setColor(PAPER)
    local name = (b.title or "The Hollow Sun"):upper()
    g.printf(b.state == "stagger" and (name .. " - STAGGERED") or name, SW / 2 - w2 / 2, 78, w2, "center")
  end

  if self.banner and not self.perkChoice then
    g.setFont(Fonts.big)
    local a = math.min(1, self.banner.t)
    g.setColor(0, 0, 0, 0.75 * a)
    g.printf(self.banner.text, 3, 183, SW, "center")
    g.setColor(D.sodium[1], D.sodium[2], D.sodium[3], a)
    g.printf(self.banner.text, 0, 180, SW, "center")
    if self.banner.sub then
      g.setFont(Fonts.med)
      g.setColor(0, 0, 0, 0.75 * a)
      g.printf(self.banner.sub, 2, 236, SW, "center")
      g.setColor(PAPER[1], PAPER[2], PAPER[3], a)
      g.printf(self.banner.sub, 0, 234, SW, "center")
    end
  end

  if self.perkChoice then
    g.setColor(0, 0, 0, 0.72)
    g.rectangle("fill", 0, 0, SW, SH)
    g.setFont(Fonts.big)
    g.setColor(D.sodium)
    g.printf(self.perkChoice.title or "Choose a relic", 0, 160, SW, "center")
    local mx, my = love.mouse.getPosition()
    local n = #self.perkChoice.options
    for i, perk in ipairs(self.perkChoice.options) do
      local x, y, w3, h = self:perkCardRect(i, n)
      local hot = mx >= x and mx <= x + w3 and my >= y and my <= y + h
      panel(x, y - (hot and 6 or 0), w3, h)
      y = y - (hot and 6 or 0)
      relicIcon(g, x + w3 / 2, y + 34, self.time, 1.6, perk.id)
      g.setFont(Fonts.cinzel)
      g.setColor(hot and D.sodium or PAPER)
      g.printf(perk.name:upper(), x + 10, y + 58, w3 - 20, "center")
      g.setColor(BRASS)
      g.rectangle("fill", x + w3 / 2 - 40, y + 86, 80, 2)
      g.setFont(Fonts.small)
      g.setColor(0.82, 0.8, 0.76)
      g.printf(perk.desc, x + 22, y + 96, w3 - 44, "center")
      g.setFont(Fonts.tiny)
      g.setColor(0.55, 0.55, 0.55)
      g.printf("[" .. i .. "]", x, y + h - 28, w3, "center")
    end
  end

  if self.shop then
    g.setColor(0, 0, 0, 0.74)
    g.rectangle("fill", 0, 0, SW, SH)
    g.setFont(Fonts.big)
    g.setColor(D.sodium)
    g.printf("The Wandering Merchant", 0, 130, SW, "center")
    g.setFont(Fonts.med)
    g.setColor(PAPER)
    g.printf("You're carrying " .. self.me.coins .. " " .. D.currency, 0, 184, SW, "center")
    local mx, my = love.mouse.getPosition()
    local kindCol = {blade = {0.75, 0.78, 0.86}, gadget = {0.55, 0.4, 0.95}, relic = {0.7, 0.5, 1}, boon = {0.6, 0.85, 1}, ration = {0.86, 0.2, 0.25}, plate = {0.55, 0.85, 1}}
    for i, it in ipairs(self.shop.items) do
      local x, y, w3, h = self:shopCardRect(i)
      local hot = not it.sold and mx >= x and mx <= x + w3 and my >= y and my <= y + h
      local afford = self.me.coins >= it.price
      panel(x, y - (hot and 4 or 0), w3, h, it.sold and 0.5 or 1)
      y = y - (hot and 4 or 0)
      local kc = kindCol[it.kind] or PAPER
      g.setColor(kc[1], kc[2], kc[3], it.sold and 0.4 or 1)
      g.rectangle("fill", x + 10, y + 10, 5, h - 20, 2, 2)
      local hasIcon = it.kind == "relic" or it.kind == "boon"
      local tw3 = w3 - 34 - (hasIcon and 30 or 0)
      if hasIcon then relicIcon(g, x + w3 - 24, y + 22, self.time, 1, it.item) end
      g.setFont(Fonts.cinzel)
      g.setColor(hot and D.sodium or PAPER)
      g.printf(it.name:upper(), x + 24, y + 10, tw3, "left")
      local _, lines = Fonts.cinzel:getWrap(it.name:upper(), tw3)
      g.setFont(Fonts.tiny)
      g.setColor(0.75, 0.74, 0.7, it.sold and 0.5 or 1)
      g.printf(it.desc or "", x + 24, y + 16 + #lines * Fonts.cinzel:getHeight(), w3 - 34, "left")
      g.setFont(Fonts.small)
      if it.sold then
        g.setColor(0.5, 0.5, 0.5)
        g.printf("SOLD", x + 24, y + h - 30, w3 - 40, "right")
      else
        g.setColor(afford and D.sodium or D.signal)
        g.printf(it.price .. " " .. D.currency, x + 24, y + h - 30, w3 - 40, "right")
        g.setColor(0.55, 0.55, 0.55)
        g.setFont(Fonts.tiny)
        g.print("[" .. i .. "]", x + 24, y + h - 27)
      end
    end
    local cost = math.floor((D.shop.reroll + 5 * self.shop.rerolls) * self:priceMul())
    local labels = {"[R] New stock - " .. cost .. " " .. D.currency, "[Q] Leave"}
    for i = 1, 2 do
      local x, y, w3, h = self:shopButtonRect(i)
      local hot = mx >= x and mx <= x + w3 and my >= y and my <= y + h
      panel(x, y, w3, h, 0.95)
      g.setFont(Fonts.small)
      g.setColor(hot and D.sodium or PAPER)
      g.printf(labels[i], x, y + 9, w3, "center")
    end
  end

  if self.paused or self.menuOpen then
    g.setColor(0, 0, 0, 0.65)
    g.rectangle("fill", 0, 0, SW, SH)
    panel(SW / 2 - 240, 230, 480, 150)
    g.setFont(Fonts.big)
    g.setColor(D.sodium)
    g.printf(self.multiplayer and "MENU" or "PAUSED", 0, 256, SW, "center")
    g.setFont(Fonts.med)
    g.setColor(PAPER)
    g.printf("Esc - resume      Q - quit to title", 0, 322, SW, "center")
  end

  -- a rune-sigil cursor
  do
    local mx, my = love.mouse.getPosition()
    local r = 10
    g.setColor(0, 0, 0, 0.8)
    g.setLineWidth(3)
    g.polygon("line", mx, my - r, mx + r, my, mx, my + r, mx - r, my)
    g.setColor(D.sodium)
    g.setLineWidth(1.5)
    g.polygon("line", mx, my - r, mx + r, my, mx, my + r, mx - r, my)
    g.line(mx - 16, my, mx - r - 2, my)
    g.line(mx + r + 2, my, mx + 16, my)
    g.line(mx, my - 16, mx, my - r - 2)
    g.line(mx, my + r + 2, mx, my + 16)
    g.circle("fill", mx, my, 1.6)
    g.setLineWidth(1)
  end
end

end
