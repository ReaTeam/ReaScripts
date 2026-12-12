-- @noindex

local M = {}

function M.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function M.lerp(a, b, t)
  return a + (b - a) * t
end

function M.round(v)
  if v >= 0 then return math.floor(v + 0.5) end
  return math.ceil(v - 0.5)
end

function M.db(x)
  return 20 * math.log(math.max(x, 1e-12)) / math.log(10)
end

function M.mean(t, a, b)
  a = a or 1
  b = b or #t
  if b < a then return 0 end
  local s = 0
  for i = a, b do s = s + t[i] end
  return s / (b - a + 1)
end

function M.sum(t, a, b)
  a = a or 1
  b = b or #t
  local s = 0
  for i = a, b do s = s + t[i] end
  return s
end

function M.median(t, a, b)
  a = a or 1
  b = b or #t
  local n = b - a + 1
  if n <= 0 then return 0 end
  local c = {}
  for i = a, b do c[#c + 1] = t[i] end
  table.sort(c)
  if n % 2 == 1 then return c[(n + 1) // 2] end
  return (c[n // 2] + c[n // 2 + 1]) / 2
end

function M.copy(v)
  if type(v) ~= 'table' then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = M.copy(x) end
  return r
end

function M.merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == 'table' and type(dst[k]) == 'table' then
      M.merge(dst[k], v)
    else
      dst[k] = M.copy(v)
    end
  end
  return dst
end

local function serialize_key(k)
  if type(k) == 'number' then return '[' .. tostring(k) .. ']' end
  return '[' .. string.format('%q', tostring(k)) .. ']'
end

local function serialize_value(v, out, seen)
  local tv = type(v)
  if tv == 'nil' then
    out[#out + 1] = 'nil'
  elseif tv == 'boolean' or tv == 'number' then
    out[#out + 1] = tostring(v)
  elseif tv == 'string' then
    out[#out + 1] = string.format('%q', v)
  elseif tv == 'table' then
    if seen[v] then error('cannot serialize cyclic table') end
    seen[v] = true
    out[#out + 1] = '{'
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
      local ta, tb = type(a), type(b)
      if ta == tb and (ta == 'number' or ta == 'string') then return a < b end
      return ta < tb
    end)
    for _, k in ipairs(keys) do
      out[#out + 1] = serialize_key(k)
      out[#out + 1] = '='
      serialize_value(v[k], out, seen)
      out[#out + 1] = ','
    end
    out[#out + 1] = '}'
    seen[v] = nil
  else
    error('cannot serialize type ' .. tv)
  end
end

function M.serialize(v)
  local out = {}
  serialize_value(v, out, {})
  return table.concat(out)
end

function M.deserialize(s)
  if type(s) ~= 'string' or s == '' then return nil end
  local chunk = load('return ' .. s, 'settings', 't', {})
  if not chunk then return nil end
  local ok, value = pcall(chunk)
  if not ok then return nil end
  return value
end

function M.rng(seed)
  local state = math.floor(seed or 1) % 2147483647
  if state <= 0 then state = state + 2147483646 end
  return function()
    state = (state * 16807) % 2147483647
    return (state - 1) / 2147483646
  end
end

function M.gauss(rng_fn)
  local u1 = math.max(rng_fn(), 1e-9)
  local u2 = rng_fn()
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
end

local NOTE_NAMES = { 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B' }

function M.note_name(n)
  n = math.floor(n)
  local pc = n % 12
  local oct = n // 12 - 1
  return NOTE_NAMES[pc + 1] .. tostring(oct)
end

function M.pitch_class_name(pc)
  return NOTE_NAMES[(pc % 12) + 1]
end

function M.hz_to_midi(hz)
  if not hz or hz <= 0 then return nil end
  return 69 + 12 * math.log(hz / 440, 2)
end

function M.midi_to_hz(n)
  return 440 * 2 ^ ((n - 69) / 12)
end

function M.format_duration(sec)
  sec = math.max(0, sec or 0)
  local m = math.floor(sec / 60)
  local s = sec - m * 60
  return string.format('%d:%05.2f', m, s)
end

function M.file_exists(path)
  local f = io.open(path, 'rb')
  if f then f:close() return true end
  return false
end

return M
