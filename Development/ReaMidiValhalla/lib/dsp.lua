-- @noindex

local M = {}

local TWO_PI = 2 * math.pi

function M.energy_db(e)
  return 10 * math.log(math.max(e, 1e-12)) / math.log(10)
end

local function smooth3(t)
  local n = #t
  local out = {}
  if n == 0 then return out end
  out[1] = t[1]
  for i = 2, n - 1 do
    out[i] = (t[i - 1] + 2 * t[i] + t[i + 1]) / 4
  end
  out[n] = t[n]
  return out
end

function M.compute_features(samples, rate)
  rate = rate or 11025
  local hop = 64
  local a_low = 1 - math.exp(-TWO_PI * 180 / rate)
  local a_mid = 1 - math.exp(-TWO_PI * 900 / rate)
  local l1, l2, mid = 0, 0, 0
  local s_low, s_high, s_full = 0, 0, 0
  local count = 0
  local low, high, full, rms = {}, {}, {}, {}
  local n = #samples
  for i = 1, n do
    local x = samples[i]
    l1 = l1 + a_low * (x - l1)
    l2 = l2 + a_low * (l1 - l2)
    mid = mid + a_mid * (x - mid)
    local hp = x - mid
    s_low = s_low + l2 * l2
    s_high = s_high + hp * hp
    s_full = s_full + x * x
    count = count + 1
    if count == hop then
      local k = #low + 1
      low[k] = s_low / hop
      high[k] = s_high / hop
      full[k] = s_full / hop
      rms[k] = math.sqrt(s_full / hop)
      s_low, s_high, s_full, count = 0, 0, 0, 0
    end
  end
  if count > 0 then
    local k = #low + 1
    low[k] = s_low / count
    high[k] = s_high / count
    full[k] = s_full / count
    rms[k] = math.sqrt(s_full / count)
  end
  local low_db, high_db, full_db = {}, {}, {}
  for i = 1, #low do
    low_db[i] = M.energy_db(low[i])
    high_db[i] = M.energy_db(high[i])
    full_db[i] = M.energy_db(full[i])
  end
  return {
    rate = rate,
    hop = hop,
    low = low,
    high = high,
    full = full,
    rms = rms,
    low_db = smooth3(low_db),
    high_db = smooth3(high_db),
    full_db = smooth3(full_db),
  }
end

function M.onset_envelope(f)
  local n = #f.high_db
  local raw = {}
  for k = 2, n do
    local dh = f.high_db[k] - f.high_db[k - 1]
    local df = f.full_db[k] - f.full_db[k - 1]
    local dl = f.low_db[k] - f.low_db[k - 1]
    local v = 0
    if dh > 0 then v = v + dh end
    if df > 0 then v = v + 0.35 * df end
    if dl > 0 then v = v + 0.5 * dl end
    raw[k] = v
  end
  raw[1] = 0
  local out = {}
  for k = 1, n do
    local a = raw[k - 1] or 0
    local b = raw[k]
    local c = raw[k + 1] or 0
    out[k] = (a + 2 * b + c) / 4
  end
  return out
end

function M.detect_onsets(odf, f, opts)
  opts = opts or {}
  local n = #odf
  if n < 4 then return {} end
  local sensitivity = (opts.sensitivity or 55) / 100
  local input = opts.input or 'auto'
  local rate = f.rate
  local hop = f.hop
  local env_rate = rate / hop
  local win = math.max(8, math.floor(0.35 * env_rate))
  local half = win // 2
  local prefix = { [0] = 0 }
  local prefix2 = { [0] = 0 }
  for i = 1, n do
    prefix[i] = prefix[i - 1] + odf[i]
    prefix2[i] = prefix2[i - 1] + odf[i] * odf[i]
  end
  local floor_level = 0
  if opts.noise_floor then floor_level = opts.noise_floor end
  local min_dist = math.floor(0.042 * env_rate)
  if input == 'processed' then min_dist = math.floor(0.048 * env_rate) end
  local k_sigma = 1.25 - 0.85 * sensitivity
  local candidates = {}
  local prev_idx = -min_dist - 1
  for i = 2, n - 1 do
    local a = math.max(1, i - half)
    local b = math.min(n, i + half)
    local cnt = b - a + 1
    local sum = prefix[b] - prefix[a - 1]
    local sum2 = prefix2[b] - prefix2[a - 1]
    local mean = sum / cnt
    local var = math.max(0, sum2 / cnt - mean * mean)
    local std = math.sqrt(var)
    local threshold = mean + k_sigma * std + floor_level
    local v = odf[i]
    if v > threshold and v >= odf[i - 1] and v >= odf[i + 1] then
      local strength = (v - threshold) / (std + 1e-6)
      strength = math.min(1, math.max(0.05, strength / 3))
      if i - prev_idx >= min_dist then
        candidates[#candidates + 1] = {
          time = (i - 1) * hop / rate,
          frame = i,
          strength = strength,
          odf = v,
        }
        prev_idx = i
      elseif #candidates > 0 then
        local last = candidates[#candidates]
        if v > last.odf then
          last.time = (i - 1) * hop / rate
          last.frame = i
          last.strength = strength
          last.odf = v
          prev_idx = i
        end
      end
    end
  end
  return candidates
end

function M.estimate_bpm(odf, rate, hop, opts)
  opts = opts or {}
  local n = #odf
  if n < 10 then return opts.fallback or 120, 0 end
  local env_rate = rate / hop
  local min_bpm = opts.min_bpm or 50
  local max_bpm = opts.max_bpm or 240
  local min_lag = math.max(2, math.floor(60 * env_rate / max_bpm))
  local max_lag = math.min(n - 2, math.ceil(60 * env_rate / min_bpm))
  if max_lag <= min_lag then return opts.fallback or 120, 0 end
  local prefix2 = { [0] = 0 }
  for i = 1, n do prefix2[i] = prefix2[i - 1] + odf[i] * odf[i] end
  local function corr(lag)
    local lag_int = math.floor(lag)
    local frac = lag - lag_int
    local function at(l)
      if l < 1 or l >= n then return 0 end
      local s = 0
      for i = l + 1, n do s = s + odf[i] * odf[i - l] end
      local e1 = prefix2[n] - prefix2[l]
      local e2 = prefix2[n - l]
      local den = math.sqrt(math.max(e1, 1e-12) * math.max(e2, 1e-12))
      return s / den
    end
    local a = at(lag_int)
    if frac <= 0 then return a end
    local b = at(lag_int + 1)
    return a + (b - a) * frac
  end
  local scores = {}
  local best_lag, best_score = min_lag, -1
  for lag = min_lag, max_lag do
    local s = corr(lag)
    local comb = s
    if lag * 2 <= max_lag then comb = comb + 0.45 * corr(lag * 2) end
    if lag * 3 <= max_lag then comb = comb + 0.2 * corr(lag * 3) end
    if lag % 2 == 0 and lag // 2 >= min_lag then comb = comb + 0.25 * corr(lag // 2) end
    scores[lag] = comb
    if comb > best_score then best_score = comb; best_lag = lag end
  end
  local lag = best_lag
  if scores[lag - 1] and scores[lag + 1] then
    local y0, y1, y2 = scores[lag - 1], scores[lag], scores[lag + 1]
    local denom = (y0 - 2 * y1 + y2)
    if math.abs(denom) > 1e-9 then
      local delta = 0.5 * (y0 - y2) / denom
      if math.abs(delta) <= 0.5 then lag = lag + delta end
    end
  end
  local bpm = 60 * env_rate / lag
  while bpm < 65 do bpm = bpm * 2 end
  while bpm > 190 do bpm = bpm / 2 end
  local pref = 1
  if bpm < 80 then pref = 0.9 elseif bpm > 170 then pref = 0.92 end
  local confidence = math.max(0, math.min(1, best_score * pref))
  return bpm, confidence, best_lag
end

function M.grid_alignment(odf, rate, hop, bpm, phase, subdivision)
  if not bpm or bpm <= 0 then return 0 end
  subdivision = subdivision or 0.25
  local env_rate = rate / hop
  local grid_frames = (60 / bpm) * subdivision * env_rate
  if grid_frames < 1 then return 0 end
  local n = #odf
  local phase_frames = (phase or 0) * (60 / bpm) * env_rate
  local acc, cnt = 0, 0
  local pos = phase_frames
  while pos < n - 2 do
    local center = math.floor(pos) + 1
    local lo = math.max(1, center - 1)
    local hi = math.min(n, center + 1)
    local mx = 0
    for i = lo, hi do if odf[i] > mx then mx = odf[i] end end
    acc = acc + mx
    cnt = cnt + 1
    pos = pos + grid_frames
  end
  if cnt == 0 then return 0 end
  local mean_all = 0
  for i = 1, n do mean_all = mean_all + odf[i] end
  mean_all = mean_all / n
  return (acc / cnt) / (mean_all + 1e-9)
end

function M.grid_fit(onsets, bpm, subdivision)
  subdivision = subdivision or 0.25
  if #onsets == 0 then return 0 end
  local beat_len = 60 / bpm
  local sx, sy, sw = 0, 0, 0
  for _, o in ipairs(onsets) do
    local frac = ((o.time / beat_len) % subdivision) / subdivision
    local ang = TWO_PI * frac
    local w = o.strength or 1
    sx = sx + math.cos(ang) * w
    sy = sy + math.sin(ang) * w
    sw = sw + w
  end
  if sw <= 0 then return 0 end
  return math.sqrt(sx * sx + sy * sy) / sw
end

function M.estimate_phase(onsets, bpm, subdivision)
  subdivision = subdivision or 0.25
  if #onsets == 0 then return 0 end
  local sx, sy, sw = 0, 0, 0
  local beat_len = 60 / bpm
  for _, o in ipairs(onsets) do
    local beat = o.time / beat_len
    local frac = (beat % subdivision) / subdivision
    local ang = TWO_PI * frac
    local w = o.strength or 1
    sx = sx + math.cos(ang) * w
    sy = sy + math.sin(ang) * w
    sw = sw + w
  end
  if sw == 0 then return 0 end
  local ang = math.atan(sy, sx)
  local frac = ang / TWO_PI
  if frac < 0 then frac = frac + 1 end
  local phase = frac * subdivision
  if phase > subdivision / 2 then phase = phase - subdivision end
  return phase
end

function M.pitch_yin(samples, rate, start_sec, dur_sec, opts)
  opts = opts or {}
  local decim = opts.decim or 2
  local prate = rate / decim
  local start = math.max(1, math.floor(start_sec * rate) + 1)
  local avail = #samples - start + 1
  local max_seconds = opts.max_seconds or 0.35
  local nsrc = math.min(avail, math.floor(math.min(dur_sec or max_seconds, max_seconds) * rate))
  if nsrc < 64 then return nil end
  local window = opts.window or 768
  local maxlag = opts.maxlag or 160
  local minlag = opts.minlag or 11
  local ns = math.min(window + maxlag, nsrc // decim)
  if ns < maxlag + 32 then return nil end
  local x = {}
  local sum_sq = 0
  local j = 0
  for i = 0, ns - 1 do
    local idx = start + i * decim
    local idx2 = idx + 1
    local v
    if idx2 <= #samples then
      v = (samples[idx] + samples[idx2]) * 0.5
    else
      v = samples[idx]
    end
    j = j + 1
    x[j] = v
    sum_sq = sum_sq + v * v
  end
  local rms = math.sqrt(sum_sq / j)
  if rms < (opts.min_rms or 0.002) then return nil, rms end
  local n = j
  local diff = {}
  local max_tau = math.min(maxlag, n - minlag - 2)
  if max_tau <= minlag then return nil, rms end
  local w = n - max_tau
  for tau = 1, max_tau do
    local s = 0
    for i = 1, w do
      local d = x[i] - x[i + tau]
      s = s + d * d
    end
    diff[tau] = s
  end
  local cmnd = {}
  local running = 0
  cmnd[0] = 1
  for tau = 1, max_tau do
    running = running + diff[tau]
    if running > 0 then
      cmnd[tau] = diff[tau] * tau / running
    else
      cmnd[tau] = 1
    end
  end
  local best_tau, best_val = nil, 1
  local threshold = opts.yin_threshold or 0.18
  for tau0 = minlag, max_tau do
    if cmnd[tau0] < threshold then
      local tau = tau0
      while tau + 1 <= max_tau and cmnd[tau + 1] < cmnd[tau] do tau = tau + 1 end
      best_tau = tau
      best_val = cmnd[tau]
      break
    end
  end
  if not best_tau then
    for tau = minlag, max_tau do
      if cmnd[tau] < best_val then best_val = cmnd[tau]; best_tau = tau end
    end
  end
  if not best_tau or best_val > 0.55 then return nil, rms end
  local tau = best_tau
  if cmnd[tau - 1] and cmnd[tau + 1] then
    local y0, y1, y2 = cmnd[tau - 1], cmnd[tau], cmnd[tau + 1]
    local denom = (y0 - 2 * y1 + y2)
    if math.abs(denom) > 1e-9 then
      local delta = 0.5 * (y0 - y2) / denom
      if math.abs(delta) <= 0.5 then tau = tau + delta end
    end
  end
  local f0 = prate / tau
  local clarity = math.max(0, math.min(1, 1 - best_val))
  return f0, rms, clarity
end

function M.low_ratio(f, onset_time)
  local env_rate = f.rate / f.hop
  local center = math.floor(onset_time * env_rate) + 1
  local a = math.max(1, center + 1)
  local b = math.min(#f.low, center + math.floor(0.06 * env_rate))
  if b < a then return 0.5 end
  local lo, hi = 0, 0
  for i = a, b do
    lo = lo + f.low[i]
    hi = hi + f.high[i]
  end
  local den = lo + hi
  if den <= 1e-12 then return 0.5 end
  return lo / den
end

function M.rms_around(f, time_sec, win_sec)
  local env_rate = f.rate / f.hop
  local center = math.floor(time_sec * env_rate) + 1
  local half = math.max(1, math.floor((win_sec or 0.03) * env_rate / 2))
  local a = math.max(1, center - half)
  local b = math.min(#f.rms, center + half)
  local s = 0
  local c = 0
  for i = a, b do s = s + f.rms[i]; c = c + 1 end
  if c == 0 then return 0 end
  return s / c
end

local MAJOR = { 6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88 }
local MINOR = { 6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17 }

local function corr_profile(hist, profile, root)
  local n = 12
  local mean_h, mean_p = 0, 0
  for i = 0, n - 1 do mean_h = mean_h + hist[i]; mean_p = mean_p + profile[i + 1] end
  mean_h = mean_h / n
  mean_p = mean_p / n
  local num, da, db = 0, 0, 0
  for i = 0, n - 1 do
    local h = hist[(i + root) % 12] - mean_h
    local p = profile[i + 1] - mean_p
    num = num + h * p
    da = da + h * h
    db = db + p * p
  end
  if da <= 0 or db <= 0 then return 0 end
  return num / math.sqrt(da * db)
end

function M.detect_key(pitches)
  local hist = {}
  for i = 0, 11 do hist[i] = 0 end
  local total = 0
  for _, p in ipairs(pitches) do
    local midi = p.midi or p
    local w = p.weight or 1
    local pc = math.floor(midi + 0.5) % 12
    hist[pc] = hist[pc] + w
    total = total + w
  end
  if total <= 0 then return 0, 'minor', 0 end
  local best_root, best_mode, best_score = 0, 'minor', -2
  for root = 0, 11 do
    local sm = corr_profile(hist, MAJOR, root)
    local sn = corr_profile(hist, MINOR, root)
    if sm > best_score then best_score = sm; best_root = root; best_mode = 'major' end
    if sn > best_score then best_score = sn; best_root = root; best_mode = 'minor' end
  end
  return best_root, best_mode, math.max(0, math.min(1, best_score))
end

function M.quantize(beat, grid, strength, phase)
  phase = phase or 0
  local g = grid or 0.25
  local q = math.floor((beat - phase) / g + 0.5) * g + phase
  local s = strength == nil and 1 or strength
  return beat + (q - beat) * s
end

function M.swing_offset(beat, grid, swing)
  local g = grid or 0.25
  local idx = math.floor(beat / g + 1e-6)
  if idx % 2 == 1 then
    return (swing or 0) / 100 * g * 0.5
  end
  return 0
end

function M.to_db(v)
  return 10 * math.log(math.max(v, 1e-12)) / math.log(10)
end

return M
