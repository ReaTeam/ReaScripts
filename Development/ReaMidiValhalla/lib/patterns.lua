-- @noindex

local util = require('lib.util')
local analyze = require('lib.analyze')
local notemap = require('lib/notemap')

local M = {}

local GRID = 0.25
local EPS = 1e-6

local function cell_of(beat)
  return math.floor(beat / GRID + 0.5)
end

local function has_event(events, beat, art)
  local c = cell_of(beat)
  for _, e in ipairs(events) do
    if e.art == art and cell_of(e.beat) == c then return e end
  end
  return nil
end

local function add_event(events, beat, art, velocity, kind)
  local e = {
    beat = beat,
    art = art,
    velocity = math.max(1, math.min(127, math.floor(velocity + 0.5))),
    kind = kind or 'skeleton',
  }
  events[#events + 1] = e
  return e
end

local function active_near(analysis, beat)
  if analyze.is_active(analysis, beat) then return true end
  if analyze.is_active(analysis, beat - GRID) then return true end
  if analyze.is_active(analysis, beat + GRID) then return true end
  return false
end

local function any_active_in_bar(analysis, b0)
  for c = 0, 15 do
    if analyze.is_active(analysis, b0 + c * GRID) then return true end
  end
  return false
end

local function grant(events, beat, art, velocity, kind)
  if has_event(events, beat, art) then return nil end
  return add_event(events, beat, art, velocity, kind)
end

local function metal_skeleton(events, analysis, s, rng)
  local density = (s.density or 60) / 100
  local complexity = (s.complexity or 60) / 100
  local total = analysis.duration / analysis.beat_len
  local bars = math.max(1, math.ceil(total / 4))
  local fills = s.fills and true or false
  local double_kick = s.double_kick and true or false
  local crash = s.crash and true or false
  local variation = math.floor(s.variation_index or 0) % 4
  local kick_patterns = {
    { 0, 8 },
    { 0, 6, 8 },
    { 0, 8, 14 },
    { 0, 6, 8, 14 },
  }
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    local bar_variation = s.test_variation and math.floor(rng() * 4) or ((variation + bar) % 4)
    if any_active_in_bar(analysis, b0) then
      local pattern_index = (bar_variation % #kick_patterns) + 1
      local base_kick = kick_patterns[pattern_index]
      for _, c in ipairs(base_kick) do
        if (c == 0 or c == 8 or density >= 0.35) and analyze.is_active(analysis, b0 + c * GRID) then
          grant(events, b0 + c * GRID, 'kick', 108 + rng() * 8, 'skeleton')
        end
      end
      if double_kick and density >= 0.2 then
        for c = 0, 15 do
          if c ~= 4 and c ~= 12 and analyze.is_active(analysis, b0 + c * GRID) then
            local p = 0.15 + 0.75 * density
            if c % 2 == 0 then p = p + 0.15 end
            if rng() < p then
              grant(events, b0 + c * GRID, 'kick', 100 + rng() * 10, 'double')
            end
          end
        end
      end
      for _, c in ipairs({ 4, 12 }) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          grant(events, b0 + c * GRID, 'snare', 110 + rng() * 8, 'skeleton')
        end
      end
      if bar_variation == 1 and analyze.is_active(analysis, b0 + 14 * GRID) then
        grant(events, b0 + 14 * GRID, 'snare', 82 + rng() * 12, 'variation')
      elseif bar_variation == 2 and analyze.is_active(analysis, b0 + 6 * GRID) then
        grant(events, b0 + 6 * GRID, 'ghost_snare', 46 + rng() * 12, 'variation')
      elseif bar_variation == 3 and analyze.is_active(analysis, b0 + 10 * GRID) then
        grant(events, b0 + 10 * GRID, 'snare', 78 + rng() * 12, 'variation')
      end
      if s.ghost then
        for c = 0, 15 do
          if c % 2 == 1 and c ~= 4 and c ~= 12 and rng() < complexity * 0.16 then
            if analyze.is_active(analysis, b0 + c * GRID) then
              grant(events, b0 + c * GRID, 'ghost_snare', 38 + rng() * 16, 'ghost')
            end
          end
        end
      end
      local hat_step = complexity >= 0.55 and 1 or 2
      if bar_variation == 1 and hat_step == 1 then hat_step = 2 end
      local hat_offset = bar_variation == 3 and 1 or 0
      for c = hat_offset, 15, hat_step do
        if c ~= 4 and c ~= 12 and analyze.is_active(analysis, b0 + c * GRID) then
          local open = (c == 15 and rng() < 0.3)
          grant(events, b0 + c * GRID, open and 'hat_open' or 'hat_closed', 72 + rng() * 12, 'hat')
        end
      end
      if crash and (bar % 4 == 0 or (bar % 8 == 4 and density > 0.6)) then
        grant(events, b0, 'crash', 104 + rng() * 8, 'crash')
      end
      if fills and bar % 4 == 3 then
        local fill_start = 12
        local n = complexity > 0.6 and 4 or 2
        for k = 0, n - 1 do
          local c = fill_start + math.floor(k * 4 / n)
          local art = k % 2 == 0 and 'tom_high' or 'tom_mid'
          if k == n - 1 then art = 'tom_low' end
          if analyze.is_active(analysis, b0 + c * GRID) then
            grant(events, b0 + c * GRID, art, 100 + rng() * 10, 'fill')
          end
        end
      end
    end
  end
end

local function rock_skeleton(events, analysis, s, rng)
  local density = (s.density or 60) / 100
  local complexity = (s.complexity or 60) / 100
  local total = analysis.duration / analysis.beat_len
  local bars = math.max(1, math.ceil(total / 4))
  local fills = s.fills and true or false
  local crash = s.crash and true or false
  local variation = math.floor(s.variation_index or 0) % 4
  local kick_patterns = {
    { 0, 8 },
    { 0, 6, 8 },
    { 0, 8, 14 },
    { 0, 6, 8, 14 },
  }
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    local bar_variation = s.test_variation and math.floor(rng() * 4) or ((variation + bar) % 4)
    if any_active_in_bar(analysis, b0) then
      local kicks = kick_patterns[(bar_variation % #kick_patterns) + 1]
      for _, c in ipairs(kicks) do
        if (c == 0 or c == 8 or density >= 0.35) and analyze.is_active(analysis, b0 + c * GRID) then
          grant(events, b0 + c * GRID, 'kick', 105 + rng() * 10, 'skeleton')
        end
      end
      for _, c in ipairs({ 4, 12 }) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          grant(events, b0 + c * GRID, 'snare', 108 + rng() * 10, 'skeleton')
        end
      end
      if bar_variation == 1 and analyze.is_active(analysis, b0 + 14 * GRID) then
        grant(events, b0 + 14 * GRID, 'ghost_snare', 42 + rng() * 12, 'variation')
      elseif bar_variation == 2 and analyze.is_active(analysis, b0 + 6 * GRID) then
        grant(events, b0 + 6 * GRID, 'snare', 80 + rng() * 12, 'variation')
      elseif bar_variation == 3 and analyze.is_active(analysis, b0 + 10 * GRID) then
        grant(events, b0 + 10 * GRID, 'ghost_snare', 42 + rng() * 12, 'variation')
      end
      if s.ghost then
        for c = 0, 15 do
          if c % 2 == 1 and c ~= 4 and c ~= 12 and rng() < complexity * 0.12 then
            if analyze.is_active(analysis, b0 + c * GRID) then
              grant(events, b0 + c * GRID, 'ghost_snare', 36 + rng() * 18, 'ghost')
            end
          end
        end
      end
      local hat_step = complexity >= 0.65 and 1 or 2
      if bar_variation == 1 and hat_step == 1 then hat_step = 2 end
      local hat_offset = bar_variation == 3 and 1 or 0
      for c = hat_offset, 15, hat_step do
        if c ~= 4 and c ~= 12 and analyze.is_active(analysis, b0 + c * GRID) then
          local open = (c == 15 and rng() < 0.25)
          grant(events, b0 + c * GRID, open and 'hat_open' or 'hat_closed', 70 + rng() * 12, 'hat')
        end
      end
      if crash and bar % 8 == 0 then
        grant(events, b0, 'crash', 104 + rng() * 8, 'crash')
      end
      if fills and bar % 4 == 3 then
        local n = complexity > 0.6 and 4 or 2
        for k = 0, n - 1 do
          local c = 12 + math.floor(k * 4 / n)
          local art = k % 2 == 0 and 'tom_high' or 'snare'
          if analyze.is_active(analysis, b0 + c * GRID) then
            grant(events, b0 + c * GRID, art, 100 + rng() * 10, 'fill')
          end
        end
      end
    end
  end
end

local function pop_skeleton(events, analysis, s, rng)
  local density = (s.density or 60) / 100
  local complexity = (s.complexity or 60) / 100
  local bars = math.max(1, math.ceil(analysis.duration / analysis.beat_len / 4))
  local variation = math.floor(s.variation_index or 0) % 4
  local kick_patterns = {
    { 0, 8 }, { 0, 6, 8 }, { 0, 8, 14 }, { 0, 6, 8, 14 },
  }
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    if any_active_in_bar(analysis, b0) then
      for _, c in ipairs(kick_patterns[(variation + bar) % 4 + 1]) do
        if analyze.is_active(analysis, b0 + c * GRID) then grant(events, b0 + c * GRID, 'kick', 102 + rng() * 12, 'pop') end
      end
      for _, c in ipairs({ 4, 12 }) do
        if analyze.is_active(analysis, b0 + c * GRID) then grant(events, b0 + c * GRID, 'snare', 100 + rng() * 12, 'backbeat') end
      end
      local extra_kick = ({ 10, 14, 2, 10 })[(variation + bar) % 4 + 1]
      if density >= 0.55 and analyze.is_active(analysis, b0 + extra_kick * GRID) then
        if not has_event(events, b0 + extra_kick * GRID, 'kick') then
          grant(events, b0 + extra_kick * GRID, 'kick', 82 + rng() * 12, 'syncopation')
        end
      end
      for c = 0, 14, 2 do
        if c ~= 4 and c ~= 12 and analyze.is_active(analysis, b0 + c * GRID) then
          grant(events, b0 + c * GRID, 'hat_closed', (c % 4 == 0 and 74 or 58) + rng() * 8, 'eighth_hat')
        end
      end
      if complexity > 0.7 and analyze.is_active(analysis, b0 + 15 * GRID) then
        grant(events, b0 + 15 * GRID, 'hat_open', 58 + rng() * 10, 'pickup')
      end
      if s.fills and bar % 4 == 3 and analyze.is_active(analysis, b0 + 14 * GRID) then
        grant(events, b0 + 14 * GRID, 'snare', 92 + rng() * 12, 'fill')
      end
      if s.crash and bar % 4 == 0 then grant(events, b0, 'crash', 92 + rng() * 12, 'crash') end
    end
  end
end

local function electronic_skeleton(events, analysis, s, rng)
  local density = (s.density or 60) / 100
  local complexity = (s.complexity or 60) / 100
  local bars = math.max(1, math.ceil(analysis.duration / analysis.beat_len / 4))
  local variation = math.floor(s.variation_index or 0) % 4
  local kick_patterns = {
    { 0, 4, 8, 12 }, { 0, 4, 10, 12 }, { 0, 6, 8, 12 }, { 0, 4, 8, 14 },
  }
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    if any_active_in_bar(analysis, b0) then
      for _, c in ipairs(kick_patterns[(variation + bar) % 4 + 1]) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          grant(events, b0 + c * GRID, 'kick', 108 + rng() * 12, 'four_on_floor')
        end
      end
      for _, c in ipairs({ 4, 12 }) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          local art = complexity > 0.72 and 'clap' or 'snare'
          grant(events, b0 + c * GRID, art, 98 + rng() * 15, 'backbeat')
        end
      end
      local step = complexity > 0.6 and 1 or 2
      for c = 0, 15, step do
        if c ~= 4 and c ~= 12 and analyze.is_active(analysis, b0 + c * GRID) then
          local art = c == 15 and complexity > 0.75 and 'hat_open' or 'hat_closed'
          grant(events, b0 + c * GRID, art, (c % 4 == 0 and 80 or 62) + rng() * 10, 'sequence_hat')
        end
      end
      local pickup = ({ 14, 6, 10, 2 })[(variation + bar) % 4 + 1]
      if density > 0.55 and analyze.is_active(analysis, b0 + pickup * GRID) and not has_event(events, b0 + pickup * GRID, 'kick') then
        grant(events, b0 + pickup * GRID, 'kick', 88 + rng() * 10, 'pickup')
      end
      if s.crash and bar % 4 == 0 then grant(events, b0, 'crash', 104 + rng() * 10, 'crash') end
    end
  end
end

local function hiphop_skeleton(events, analysis, s, rng)
  local density = (s.density or 60) / 100
  local complexity = (s.complexity or 60) / 100
  local bars = math.max(1, math.ceil(analysis.duration / analysis.beat_len / 4))
  local variation = math.floor(s.variation_index or 0) % 4
  local kick_patterns = {
    { 0, 10 }, { 0, 6, 10 }, { 0, 10, 14 }, { 0, 6, 10, 14 },
  }
  local snare_patterns = {
    { 8, 14 }, { 4, 12 }, { 8 }, { 8, 12 },
  }
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    if any_active_in_bar(analysis, b0) then
      for _, c in ipairs(kick_patterns[(variation + bar) % 4 + 1]) do
        if analyze.is_active(analysis, b0 + c * GRID) then grant(events, b0 + c * GRID, 'kick', 102 + rng() * 14, 'hiphop_kick') end
      end
      for _, c in ipairs(snare_patterns[(variation + bar) % 4 + 1]) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          local ghost = (c ~= 8 or variation == 2)
          grant(events, b0 + c * GRID, ghost and 'ghost_snare' or 'snare', (ghost and 50 or 104) + rng() * 12, 'half_time')
        end
      end
      local hat_step = variation == 2 and 1 or 2
      local hat_offset = variation == 3 and 1 or 0
      for c = hat_offset, 15, hat_step do
        if analyze.is_active(analysis, b0 + c * GRID) then
          local art = c == 14 and variation == 2 and 'hat_open' or 'hat_closed'
          grant(events, b0 + c * GRID, art, (c % 4 == 0 and 76 or 54) + rng() * 12, 'eighth_hat')
        end
      end
      if complexity > 0.7 and variation ~= 1 and analyze.is_active(analysis, b0 + 15 * GRID) then
        grant(events, b0 + 15 * GRID, 'hat_closed', 42 + rng() * 8, 'pickup')
      end
      if s.crash and bar % 8 == 0 then grant(events, b0, 'crash', 92 + rng() * 10, 'crash') end
    end
  end
end

local function jazz_skeleton(events, analysis, s, rng)
  local density = (s.density or 60) / 100
  local complexity = (s.complexity or 60) / 100
  local bars = math.max(1, math.ceil(analysis.duration / analysis.beat_len / 4))
  local variation = math.floor(s.variation_index or 0) % 4
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    if any_active_in_bar(analysis, b0) then
      local ride_cells = ({ { 0, 4, 8, 12 }, { 0, 4, 12 }, { 0, 4, 8, 12 }, { 0, 8, 12 } })[(variation + bar) % 4 + 1]
      for _, c in ipairs(ride_cells) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          local art = (c == 12 and complexity > 0.65) and 'ride_bell' or 'ride'
          grant(events, b0 + c * GRID, art, (c == 0 and 86 or 65) + rng() * 12, 'ride_time')
        end
      end
      local kick_cell = ({ 0, 0, 8, 0 })[(variation + bar) % 4 + 1]
      if analyze.is_active(analysis, b0 + kick_cell * GRID) then grant(events, b0 + kick_cell * GRID, 'kick', 60 + rng() * 14, 'feathered_kick') end
      for _, c in ipairs({ 4, 12 }) do
        if analyze.is_active(analysis, b0 + c * GRID) then
          if rng() < 0.2 + density * 0.3 + (((variation + bar + c) % 3 == 0) and 0.25 or 0) then
            local art = complexity > 0.65 and 'sidestick' or 'snare'
            grant(events, b0 + c * GRID, art, 48 + rng() * 24, 'comping')
          end
          if analyze.is_active(analysis, b0 + (c - 1) * GRID) and complexity > 0.5 then
            grant(events, b0 + (c - 1) * GRID, 'hat_closed', 44 + rng() * 10, 'offbeat_hat')
          end
        end
      end
      if s.fills and bar % 4 == 3 and analyze.is_active(analysis, b0 + 14 * GRID) then
        grant(events, b0 + 14 * GRID, 'tom_mid', 58 + rng() * 16, 'fill')
      end
      if s.crash and bar % 8 == 0 then grant(events, b0, 'crash', 68 + rng() * 12, 'crash') end
    end
  end
end

local function variation_overlay(events, analysis, s)
  local variation = math.floor(s.variation_index or 0) % 4
  if variation == 0 then return end
  local bars = math.max(1, math.ceil(analysis.duration / analysis.beat_len / 4))
  for bar = 0, bars - 1 do
    local b0 = bar * 4
    if variation == 1 then
      for _, cell in ipairs({ 4, 12 }) do
        local beat = b0 + cell * GRID
        if active_near(analysis, beat) and not has_event(events, beat, 'kick') then
          grant(events, beat, 'kick', 78, 'variation')
        end
      end
    elseif variation == 2 then
      for _, cell in ipairs({ 4, 12 }) do
        local beat = b0 + cell * GRID
        if active_near(analysis, beat) then grant(events, beat, 'ghost_snare', 48, 'variation') end
      end
    elseif s.style == 'jazz' then
      for _, cell in ipairs({ 4, 12 }) do
        local beat = b0 + cell * GRID
        if active_near(analysis, beat) then grant(events, beat, 'ride_bell', 72, 'variation') end
      end
    else
      for _, cell in ipairs({ 4, 12 }) do
        local beat = b0 + cell * GRID
        if active_near(analysis, beat) then grant(events, beat, 'hat_open', 68, 'variation') end
      end
    end
  end
end

local function accent_overlay(events, analysis, s, rng)
  local sensitivity = (s.accents or 60) / 100
  if sensitivity <= 0 then return end
  for _, note in ipairs(analysis.notes) do
    if active_near(analysis, note.beat) then
      local cell = cell_of(note.beat)
      local beat = cell * GRID
      local strength = note.strength or 0.3
      if note.low_ratio >= 0.55 then
        local existing = has_event(events, beat, 'kick')
        if existing then
          existing.velocity = math.min(127, existing.velocity + strength * 12)
        elseif rng() < sensitivity * (0.35 + 0.65 * strength) then
          add_event(events, beat, 'kick', 88 + strength * 35, 'accent')
        end
      else
        local existing = has_event(events, beat, 'snare')
        if existing then
          existing.velocity = math.min(127, existing.velocity + strength * 10)
        elseif rng() < sensitivity * (0.3 + 0.7 * strength) then
          local art = (s.ghost and strength < 0.35) and 'ghost_snare' or 'snare'
          add_event(events, beat, art, art == 'ghost_snare' and 40 + strength * 30 or 90 + strength * 30, 'accent')
        end
      end
    end
  end
end

local function finalize(events, analysis, s, rng)
  local beat_len = analysis.beat_len
  local swing = s.swing or 0
  local hum_time = (s.humanize_time or 0) / 1000
  local hum_vel = s.humanize_vel or 0
  local total_beats = analysis.duration / beat_len
  local time_scale = {
    kick = 0.65, snare = 1.0, ghost_snare = 1.15, sidestick = 1.0, clap = 0.9,
    hat_closed = 1.25, hat_open = 1.1, ride = 1.15, ride_bell = 1.1,
    crash = 0.7, china = 0.75, splash = 0.8, tom_low = 0.9, tom_mid = 0.9, tom_high = 0.9,
  }
  local velocity_scale = {
    kick = 0.75, snare = 1.0, ghost_snare = 1.15, sidestick = 1.0, clap = 0.9,
    hat_closed = 1.35, hat_open = 1.2, ride = 1.15, ride_bell = 1.2,
    crash = 0.75, china = 0.8, splash = 0.85, tom_low = 0.9, tom_mid = 0.9, tom_high = 0.9,
  }
  local out = {}
  for _, e in ipairs(events) do
    local beat = e.beat
    if active_near(analysis, beat) and beat >= -1e-6 and beat <= total_beats + 1e-6 then
      beat = beat + util.clamp(swing, 0, 100) / 100 * GRID * ((cell_of(beat) % 2 == 1) and 0.5 or 0)
      if hum_time > 0 then
        beat = beat + util.gauss(rng) * hum_time / beat_len * (time_scale[e.art] or 1)
      end
      if hum_vel > 0 then
        e.velocity = e.velocity + util.gauss(rng) * hum_vel * (velocity_scale[e.art] or 1)
      end
      e.velocity = math.max(1, math.min(127, math.floor(e.velocity + 0.5)))
      e.beat = util.clamp(beat, 0, total_beats)
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b)
    if math.abs(a.beat - b.beat) < 1e-6 then return a.art < b.art end
    return a.beat < b.beat
  end)
  local dedup = {}
  for _, e in ipairs(out) do
    local prev = dedup[#dedup]
    if prev and prev.art == e.art and math.abs(prev.beat - e.beat) < 0.02 then
      if e.velocity > prev.velocity then prev.velocity = e.velocity end
    else
      dedup[#dedup + 1] = e
    end
  end
  for _, e in ipairs(dedup) do
    e.length = (e.art == 'crash' or e.art == 'china' or e.art == 'ride') and 0.25 or 0.1
    e.pitch = notemap.note(s.map or 'gm', e.art, s.user_maps)
  end
  local mapped = {}
  for _, e in ipairs(dedup) do
    if e.pitch then mapped[#mapped + 1] = e end
  end
  return mapped
end

function M.seed_for(analysis, s)
  local seed = 2166136261
  local style_hash = 0
  for i = 1, #(s.style or '') do style_hash = (style_hash * 31 + s.style:byte(i)) % 2147483647 end
  local vals = {
    math.floor((s.density or 0) * 7 + 3),
    math.floor((s.complexity or 0) * 11 + 5),
    math.floor((s.accents or 0) * 13 + 7),
    math.floor((s.swing or 0) * 17 + 11),
    math.floor((analysis.duration or 0) * 10),
    #(analysis.onsets or {}),
    analysis.key_root or 0,
    style_hash,
    math.floor(s.variation_seed or 0),
  }
  for _, v in ipairs(vals) do
    seed = (seed * 1103515245 + (v % 2147483647)) % 2147483647
  end
  if seed <= 0 then seed = 1 end
  return seed
end

function M.generate(analysis, s)
  if s.meter == '3/4' and analysis.beat_len and analysis.beat_len > 0 then
    local scale = 4 / 3
    local normalized = {}
    for k, v in pairs(analysis) do normalized[k] = v end
    normalized.beat_len = analysis.beat_len / scale
    normalized.bar_beats = 4
    normalized.activity = {}
    for k, v in pairs(analysis.activity or {}) do normalized.activity[k] = v end
    normalized.activity.cell = (analysis.activity and analysis.activity.cell or GRID) * scale
    normalized.notes = {}
    for i, note in ipairs(analysis.notes or {}) do
      normalized.notes[i] = {}
      for k, v in pairs(note) do normalized.notes[i][k] = v end
      normalized.notes[i].beat = note.beat * scale
    end
    local normalized_settings = util.copy(s)
    normalized_settings.meter = '4/4'
    local events = M.generate(normalized, normalized_settings)
    for _, event in ipairs(events) do
      event.beat = event.beat / scale
      event.length = (event.length or 0.1) / scale
    end
    return events
  end

  local rng = util.rng(M.seed_for(analysis, s))
  local events = {}
  local skeletons = {
    metal = metal_skeleton,
    rock = rock_skeleton,
    pop = pop_skeleton,
    electronic = electronic_skeleton,
    hiphop = hiphop_skeleton,
    jazz = jazz_skeleton,
  }
  local skeleton = skeletons[s.style] or metal_skeleton
  skeleton(events, analysis, s, rng)
  variation_overlay(events, analysis, s)
  accent_overlay(events, analysis, s, rng)
  return finalize(events, analysis, s, rng)
end

return M
