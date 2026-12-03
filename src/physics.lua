-- Axis-separated AABB vs tile-grid collision. Tile 1 = solid, 2 = one-way platform.
local Phys = {}
local floor = math.floor

local function step(e, L, dt, drop)
  local T = L.TILE
  if e.vx ~= 0 then
    local nx = e.x + e.vx * dt
    local ty1, ty2 = floor(e.y / T) + 1, floor((e.y + e.h - 0.01) / T) + 1
    if e.vx > 0 then
      local tx = floor((nx + e.w) / T) + 1
      for ty = ty1, ty2 do
        if L:isSolid(tx, ty) then nx = (tx - 1) * T - e.w; e.vx = 0; e.wallHit = 1; break end
      end
    else
      local tx = floor(nx / T) + 1
      for ty = ty1, ty2 do
        if L:isSolid(tx, ty) then nx = tx * T; e.vx = 0; e.wallHit = -1; break end
      end
    end
    e.x = nx
  end

  local ny = e.y + e.vy * dt
  local tx1, tx2 = floor(e.x / T) + 1, floor((e.x + e.w - 0.01) / T) + 1
  if e.vy > 0 then
    local ty = floor((ny + e.h) / T) + 1
    local surface = (ty - 1) * T
    for tx = tx1, tx2 do
      local t = L:get(tx, ty)
      if (t ~= 0 and t ~= 2) or (t == 2 and not drop and e.y + e.h <= surface + 0.5) then
        ny = surface - e.h; e.vy = 0; e.onGround = true; break
      end
    end
  elseif e.vy < 0 then
    local ty = floor(ny / T) + 1
    for tx = tx1, tx2 do
      if L:isSolid(tx, ty) then ny = ty * T; e.vy = 0; break end
    end
  end
  e.y = ny
end

function Phys.move(e, L, dt, drop)
  -- ride along with the moving platform we stood on last frame
  if e.ride then
    local x1, y1 = L:moverPos(e.ride, L.clock - dt)
    local x2, y2 = L:moverPos(e.ride, L.clock)
    local nx, ny = e.x + (x2 - x1), e.y + (y2 - y1)
    if not L:rectSolid(nx, ny, e.w, e.h) then e.x, e.y = nx, ny end
  end
  e.ride = nil
  e.onGround = false
  e.wallHit = nil
  local prevBottom = e.y + e.h
  local d = math.max(math.abs(e.vx), math.abs(e.vy)) * dt
  local steps = math.max(1, math.ceil(d / 10))
  local sdt = dt / steps
  for _ = 1, steps do step(e, L, sdt, drop) end
  -- land on moving platforms (one-way, from above)
  if L.movers[1] and e.vy >= 0 and not drop then
    local bottom = e.y + e.h
    for _, m in ipairs(L.movers) do
      local mx, my = L:moverPos(m)
      if e.x + e.w > mx + 2 and e.x < mx + m.w - 2 and bottom >= my - 1 and prevBottom <= my + 8 then
        e.y, e.vy, e.onGround, e.ride = my - e.h, 0, true, m
        break
      end
    end
  end
end

return Phys
