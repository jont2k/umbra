-- Tiny, safe serializer for network messages (no load()/eval of remote data).
-- Supports numbers, strings, booleans and nested tables (arrays or string/number keyed maps).
local S = {}
local fmt, concat, byte, sub, char = string.format, table.concat, string.byte, string.sub, string.char

local function escape(s)
  return (s:gsub('[%c"\\\128-\255]', function(c) return fmt("\\%03d", byte(c)) end))
end

local encodeValue

local function encodeTable(t, out)
  local n, count, isArray = #t, 0, true
  for k in pairs(t) do
    count = count + 1
    if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then isArray = false end
  end
  if isArray and count == n then
    out[#out + 1] = "["
    for i = 1, n do
      if i > 1 then out[#out + 1] = "," end
      encodeValue(t[i], out)
    end
    out[#out + 1] = "]"
  else
    out[#out + 1] = "{"
    local first = true
    for k, v in pairs(t) do
      local kt = type(k)
      if kt == "string" or kt == "number" then
        if not first then out[#out + 1] = "," end
        first = false
        encodeValue(k, out)
        out[#out + 1] = ":"
        encodeValue(v, out)
      end
    end
    out[#out + 1] = "}"
  end
end

function encodeValue(v, out)
  local t = type(v)
  if t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then v = 0 end
    if v % 1 == 0 and v > -1e15 and v < 1e15 then out[#out + 1] = fmt("%d", v)
    else out[#out + 1] = fmt("%.3f", v) end
  elseif t == "string" then out[#out + 1] = '"' .. escape(v) .. '"'
  elseif t == "boolean" then out[#out + 1] = v and "T" or "F"
  elseif t == "table" then encodeTable(v, out)
  else out[#out + 1] = "N" end
end

function S.encode(v)
  local out = {}
  encodeValue(v, out)
  return concat(out)
end

local decodeValue
function decodeValue(s, i)
  local c = sub(s, i, i)
  if c == "[" then
    local t, n = {}, 0
    i = i + 1
    if sub(s, i, i) == "]" then return t, i + 1 end
    while true do
      local v
      v, i = decodeValue(s, i)
      n = n + 1
      t[n] = v
      local d = sub(s, i, i)
      if d == "," then i = i + 1
      elseif d == "]" then return t, i + 1
      else error("bad array") end
    end
  elseif c == "{" then
    local t = {}
    i = i + 1
    if sub(s, i, i) == "}" then return t, i + 1 end
    while true do
      local k, v
      k, i = decodeValue(s, i)
      if sub(s, i, i) ~= ":" then error("bad map") end
      v, i = decodeValue(s, i + 1)
      if k ~= nil then t[k] = v end
      local d = sub(s, i, i)
      if d == "," then i = i + 1
      elseif d == "}" then return t, i + 1
      else error("bad map") end
    end
  elseif c == '"' then
    local buf = {}
    i = i + 1
    while true do
      local ch = sub(s, i, i)
      if ch == "" then error("unterminated string") end
      if ch == '"' then return concat(buf), i + 1 end
      if ch == "\\" then
        local code = tonumber(sub(s, i + 1, i + 3))
        if not code then error("bad escape") end
        buf[#buf + 1] = char(code)
        i = i + 4
      else
        buf[#buf + 1] = ch
        i = i + 1
      end
    end
  elseif c == "T" then return true, i + 1
  elseif c == "F" then return false, i + 1
  elseif c == "N" then return nil, i + 1
  else
    local m = s:match("^-?%d+%.?%d*", i)
    if not m then error("bad value") end
    return tonumber(m), i + #m
  end
end

function S.decode(str)
  if type(str) ~= "string" then return nil end
  local ok, v = pcall(decodeValue, str, 1)
  if ok then return v end
  return nil
end

return S
