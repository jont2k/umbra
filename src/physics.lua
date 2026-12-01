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
      if t == 1 or (t == 2 and not drop and e.y + e.h <= surface + 0.5) then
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
  e.onGround = false
  e.wallHit = nil
  local d = math.max(math.abs(e.vx), math.abs(e.vy)) * dt
  local steps = math.max(1, math.ceil(d / 10))
  local sdt = dt / steps
  for _ = 1, steps do step(e, L, sdt, drop) end
end

return Phys
