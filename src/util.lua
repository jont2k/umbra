-- Small math / table helpers shared by every module.
local U = {}

U.atan2 = math.atan2 or math.atan
U.unpack = unpack or table.unpack

function U.clamp(v, a, b)
  if v < a then return a elseif v > b then return b end
  return v
end

function U.lerp(a, b, t) return a + (b - a) * t end

function U.approach(v, target, step)
  if v < target then return math.min(v + step, target) end
  return math.max(v - step, target)
end

function U.dist(x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  return math.sqrt(dx * dx + dy * dy)
end

function U.aabb(ax, ay, aw, ah, bx, by, bw, bh)
  return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end

function U.circleRect(cx, cy, r, rx, ry, rw, rh)
  local nx = U.clamp(cx, rx, rx + rw)
  local ny = U.clamp(cy, ry, ry + rh)
  local dx, dy = cx - nx, cy - ny
  return dx * dx + dy * dy <= r * r
end

-- Distance from a point to a line segment.
function U.segDist(px, py, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local len2 = dx * dx + dy * dy
  local t = 0
  if len2 > 0 then t = U.clamp(((px - x1) * dx + (py - y1) * dy) / len2, 0, 1) end
  return U.dist(px, py, x1 + dx * t, y1 + dy * t)
end

-- Does a rectangle touch a thick line segment? (center-based approximation)
function U.rectSeg(rx, ry, rw, rh, x1, y1, x2, y2, thick)
  return U.segDist(rx + rw / 2, ry + rh / 2, x1, y1, x2, y2) <= thick + math.min(rw, rh) / 2
end

-- In-place removal of every element for which pred(v) is true.
function U.removeIf(list, pred)
  local n, j = #list, 1
  for i = 1, n do
    local v = list[i]
    if not pred(v) then list[j] = v; j = j + 1 end
  end
  for i = j, n do list[i] = nil end
end

return U
