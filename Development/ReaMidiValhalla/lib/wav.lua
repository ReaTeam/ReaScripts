-- @noindex

local M = {}

local function read_u16(s, pos) return string.unpack('<I2', s, pos) end
local function read_u32(s, pos) return string.unpack('<I4', s, pos) end

local function parse_fmt(data, pos, size)
  local tag, channels, rate, _, _, bits = string.unpack('<I2I2I4I4I2I2', data, pos)
  local fmt = {
    tag = tag,
    channels = channels,
    rate = rate,
    bits = bits,
    size = size,
  }
  if tag == 0xFFFE and size >= 40 then
    local valid_bits, channel_mask = string.unpack('<I2I4', data, pos + 18)
    fmt.valid_bits = valid_bits
    fmt.channel_mask = channel_mask
    fmt.subformat = string.unpack('<I4', data, pos + 24)
  end
  return fmt
end

local function bytes_per_sample(fmt)
  return math.max(1, fmt.bits // 8)
end

local function decode_int(s, pos, bytes, bits)
  if bytes == 1 then
    local v = string.unpack('<i1', s, pos)
    return (v - 128) / 128
  elseif bytes == 2 then
    local v = string.unpack('<i2', s, pos)
    return v / 32768
  elseif bytes == 3 then
    local v = string.unpack('<i3', s, pos)
    return v / 8388608
  elseif bytes == 4 then
    local v = string.unpack('<i4', s, pos)
    return v / 2147483648
  end
  return 0
end

local function decode_float(s, pos, bytes)
  if bytes == 4 then
    return string.unpack('<f4', s, pos)
  elseif bytes == 8 then
    return string.unpack('<f8', s, pos)
  end
  return 0
end

local function is_float(fmt)
  if fmt.tag == 3 then return true end
  if fmt.tag == 0xFFFE and fmt.subformat then
    return fmt.subformat == 3
  end
  return false
end

local function decode_sample(data, pos, fmt, bytes)
  local v
  if is_float(fmt) then
    v = decode_float(data, pos, bytes)
  else
    v = decode_int(data, pos, bytes, fmt.bits)
  end
  if v ~= v then return 0 end
  if v > 1 then return 1 end
  if v < -1 then return -1 end
  return v
end

function M.info(path)
  local f = io.open(path, 'rb')
  if not f then return nil, 'cannot open file' end
  local head = f:read(12)
  if not head or #head < 12 then f:close() return nil, 'short header' end
  local riff, _, wave = string.unpack('<c4I4c4', head)
  if riff ~= 'RIFF' or wave ~= 'WAVE' then f:close() return nil, 'not a RIFF/WAVE file' end
  local fmt, data_size
  while true do
    local chunk = f:read(8)
    if not chunk or #chunk < 8 then break end
    local id, size = string.unpack('<c4I4', chunk)
    if id == 'fmt ' then
      local body = f:read(size)
      if not body then break end
      fmt = parse_fmt(body, 1, size)
      if size % 2 == 1 then f:seek('cur', 1) end
    elseif id == 'data' then
      data_size = size
      break
    else
      f:seek('cur', size + (size % 2))
    end
  end
  f:close()
  if not fmt or not data_size then return nil, 'missing fmt or data chunk' end
  return {
    sample_rate = fmt.rate,
    channels = fmt.channels,
    bits = fmt.bits,
    frames = data_size // (bytes_per_sample(fmt) * fmt.channels),
    duration = (data_size // (bytes_per_sample(fmt) * fmt.channels)) / fmt.rate,
    float = is_float(fmt),
  }
end

function M.read(path, target_rate)
  local f = io.open(path, 'rb')
  if not f then return nil, 'cannot open file' end
  local head = f:read(12)
  if not head or #head < 12 then f:close() return nil, 'short header' end
  local riff, _, wave = string.unpack('<c4I4c4', head)
  if riff ~= 'RIFF' or wave ~= 'WAVE' then f:close() return nil, 'not a RIFF/WAVE file' end
  local fmt, data, data_size
  while true do
    local chunk = f:read(8)
    if not chunk or #chunk < 8 then break end
    local id, size = string.unpack('<c4I4', chunk)
    if id == 'fmt ' then
      local body = f:read(size)
      if not body then break end
      fmt = parse_fmt(body, 1, size)
      if size % 2 == 1 then f:seek('cur', 1) end
    elseif id == 'data' then
      data = f:read(size)
      data_size = size
      break
    else
      f:seek('cur', size + (size % 2))
    end
  end
  f:close()
  if not fmt or not data then return nil, 'missing fmt or data chunk' end
  if fmt.channels < 1 then return nil, 'bad channel count' end
  if fmt.bits ~= 8 and fmt.bits ~= 16 and fmt.bits ~= 24 and fmt.bits ~= 32 and fmt.bits ~= 64 then
    return nil, 'unsupported bit depth: ' .. tostring(fmt.bits)
  end
  local bytes = bytes_per_sample(fmt)
  local frame_bytes = bytes * fmt.channels
  local frames = data_size // frame_bytes
  local src_rate = fmt.rate
  local out_rate = target_rate or src_rate
  local ratio = src_rate / out_rate
  local out_frames = math.floor(frames / ratio)
  local samples = {}
  if fmt.channels == 1 then
    for i = 0, out_frames - 1 do
      local pos = math.floor(i * ratio)
      local p = pos * frame_bytes + 1
      samples[i + 1] = decode_sample(data, p, fmt, bytes)
    end
  else
    for i = 0, out_frames - 1 do
      local pos = i * ratio
      local p0 = math.floor(pos)
      local p1 = math.min(p0 + 1, frames - 1)
      local frac = pos - p0
      local s = 0
      for c = 0, fmt.channels - 1 do
        local a = decode_sample(data, p0 * frame_bytes + c * bytes + 1, fmt, bytes)
        local b = decode_sample(data, p1 * frame_bytes + c * bytes + 1, fmt, bytes)
        s = s + a + (b - a) * frac
      end
      samples[i + 1] = s / fmt.channels
    end
  end
  return {
    rate = out_rate,
    source_rate = src_rate,
    channels = fmt.channels,
    bits = fmt.bits,
    duration = out_frames / out_rate,
    samples = samples,
  }
end

function M.make_test_signal(rate, duration, fn)
  local n = math.floor(rate * duration)
  local samples = {}
  for i = 0, n - 1 do
    samples[i + 1] = fn(i / rate, i)
  end
  return { rate = rate, duration = duration, samples = samples, channels = 1 }
end

return M
