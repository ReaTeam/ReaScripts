-- @noindex

local util = require('lib.util')
local dsp = require('lib.dsp')
local analyze = require('lib.analyze')
local notemap = require('lib/notemap')

local M = {}

local GRID = 0.25

local function seed_for(analysis, s)
  local seed = 2246822519
  local vals = {
    math.floor((s.octave or 1) * 3 + 1),
    math.floor((s.quantize or 100) * 5 + 7),
    math.floor((s.follow or 100) * 11 + 3),
    math.floor((s.min_note or 28) * 13),
    math.floor((s.max_note or 55) * 17),
    #(analysis.notes or {}),
    analysis.key_root or 0,
    (s.mode == 'root' and 3) or (s.mode == 'track' and 2) or 1,
    math.floor(s.variation_seed or 0),
  }
  for _, v in ipairs(vals) do
    seed = (seed * 1664525 + (v % 2147483647)) % 2147483647
  end
  if seed <= 0 then seed = 1 end
  return seed
end

function M.root_midi(analysis, s)
  local pc
  if s.key_mode == 'override' then
    pc = math.floor((s.key_root or 0) % 12)
  else
    pc = math.floor((analysis.key_root or 0) % 12)
  end
  local n = 24 + pc
  local min_note = s.min_note or 28
  local max_note = s.max_note or 55
  while n < min_note do n = n + 12 end
  while n > max_note do n = n - 12 end
  if n < min_note then n = min_note end
  if n > max_note then n = max_note end
  return n
end

local function adjust_range(midi, s)
  local octave = s.octave or 1
  local target = midi - 12 * octave
  local min_note = s.min_note or 28
  local max_note = s.max_note or 55
  while target < min_note do target = target + 12 end
  while target > max_note do target = target - 12 end
  if target < min_note then target = min_note end
  if target > max_note then target = max_note end
  return target
end

function M.generate(analysis, s)
  local rng = util.rng(seed_for(analysis, s))
  local variation = math.floor(s.variation_index or 0) % 4
  local root = M.root_midi(analysis, s)
  local quant = (s.quantize or 100) / 100
  local phase = analysis.phase or 0
  local beat_len = analysis.beat_len
  local hum_time = (s.humanize_time or 0) / 1000
  local hum_vel = (s.humanize_vel or 0)
  local follow = (s.follow or 85) / 100
  local mode = s.mode or 'auto'
  local total_beats = analysis.duration / beat_len
  local raw = {}
  local note_index = 0
  for _, note in ipairs(analysis.notes) do
    if analyze.is_active(analysis, note.beat) then
      local strength = note.strength or 0.3
      local strong = (math.floor(note.beat / GRID + 0.5) % 4) == 0
      local include = true
      if follow < 1 and strength < (1 - follow) * 0.5 and not strong then include = false end
      if include then
        note_index = note_index + 1
        local midi
        if mode == 'track' then
          midi = note.midi
        elseif mode == 'root' then
          midi = nil
        else
          if note.monophonic and note.midi then midi = note.midi end
        end
        if not midi then
          local bar_chord = analysis.chords and analysis.chords[math.floor(note.beat / (analysis.bar_beats or 4)) + 1]
          if s.key_mode ~= 'override' and bar_chord and bar_chord.confidence >= 0.58 then
            midi = adjust_range(24 + bar_chord.root, s)
          else
            midi = root
          end
        end
        -- Cycle through four bass arrangements on consecutive generations:
        -- root/fifth movement, octave emphasis, and a more active fifth pattern.
        local bar = math.floor(note.beat / (analysis.bar_beats or 4))
        local shift = 0
        if variation == 1 and (bar % 2 == 1) then shift = 7
        elseif variation == 2 and (bar % 2 == 1) then shift = -5
        elseif variation == 3 and (note_index % 2 == 0) then shift = 7 end
        if note_index == 1 then
          if variation == 1 then shift = 7
          elseif variation == 2 then shift = -5
          elseif variation == 3 then shift = 12 end
        end
        if shift ~= 0 then
          local min_note = s.min_note or 28
          local max_note = s.max_note or 55
          local choices = { midi + shift, midi - shift, midi + 7, midi - 5, midi + 12, midi - 12 }
          for _, candidate in ipairs(choices) do
            if candidate >= min_note and candidate <= max_note and candidate ~= midi then
              midi = candidate
              break
            end
          end
        end
        local beat = dsp.quantize(note.beat, GRID, quant, phase)
        if beat >= 0 and beat <= total_beats then
          raw[#raw + 1] = {
            beat = beat,
            pitch = adjust_range(util.round(midi), s),
            velocity = util.clamp(82 + strength * 32, 1, 127),
            strength = strength,
          }
        end
      end
    end
  end
  if #raw == 0 then
    local bar_beats = analysis.bar_beats or 4
    local total = math.max(1, math.ceil(total_beats / bar_beats))
    for bar = 0, total - 1 do
      local b0 = bar * bar_beats
      if analyze.is_active(analysis, b0) then
        raw[#raw + 1] = { beat = b0, pitch = root, velocity = 100, strength = 0.5 }
      end
    end
  end
  table.sort(raw, function(a, b) return a.beat < b.beat end)
  local merged = {}
  for _, e in ipairs(raw) do
    local prev = merged[#merged]
    if prev and prev.pitch == e.pitch and e.beat - prev.beat < 0.07 then
      prev.velocity = math.max(prev.velocity, e.velocity)
      prev.beat_next = e.beat
    else
      merged[#merged + 1] = { beat = e.beat, pitch = e.pitch, velocity = e.velocity }
    end
  end
  local events = {}
  for i, e in ipairs(merged) do
    local next_beat = merged[i + 1] and merged[i + 1].beat or (e.beat + 1.0)
    local gap = math.max(0.1, next_beat - e.beat)
    local length = math.min(0.9, math.max(0.1, gap * 0.92))
    local beat = e.beat
    if hum_time > 0 then
      beat = beat + util.gauss(rng) * hum_time / beat_len * 0.4
    end
    local vel = e.velocity
    if hum_vel > 0 then vel = vel + util.gauss(rng) * hum_vel * 0.5 end
    beat = util.clamp(beat, 0, total_beats)
    events[#events + 1] = {
      beat = beat,
      length = length,
      pitch = e.pitch,
      velocity = math.max(1, math.min(127, math.floor(vel + 0.5))),
      art = 'sustain',
    }
  end
  return events
end

function M.map_for(s)
  return s.map or notemap.bass_preset()
end

return M
