-- @noindex

local analyze = require('lib.analyze')
local util = require('lib.util')

local M = {}

local MAJOR = { 0, 2, 4, 5, 7, 9, 11 }
local MINOR = { 0, 2, 3, 5, 7, 8, 10 }
local MAJOR_PROGRESSION = { 1, 5, 6, 4 }
local MINOR_PROGRESSION = { 1, 6, 3, 7 }

local function active_in_bar(analysis, start)
  local bar_beats = analysis.bar_beats or 4
  for beat = 0, bar_beats - 0.25, 0.25 do
    if analyze.is_active(analysis, start + beat) then return true end
  end
  return false
end

function M.generate(analysis, settings)
  if not analysis or not analysis.beat_len or analysis.beat_len <= 0 then return {} end
  local scale = analysis.key_mode == 'major' and MAJOR or MINOR
  local progression = analysis.key_mode == 'major' and MAJOR_PROGRESSION or MINOR_PROGRESSION
  local root = math.floor(analysis.key_root or 0) % 12
  local octave = math.floor(settings.octave or 0)
  local total_beats = analysis.duration / analysis.beat_len
  local bar_beats = analysis.bar_beats or 4
  local bars = math.ceil(total_beats / bar_beats)
  local events = {}
  local seed = math.floor((analysis.bpm or 120) * 1009 + (analysis.key_root or 0) * 9176 + (settings.variation_seed or 0)) % 2147483647
  local rng = util.rng(seed > 0 and seed or 1)
  local time_spread = (settings.humanize_time or 0) / 1000 / analysis.beat_len
  local velocity_spread = settings.humanize_vel or 0
  for bar = 0, bars - 1 do
    local start = bar * bar_beats
    if active_in_bar(analysis, start) then
      local detected = analysis.chords and analysis.chords[bar + 1]
      local use_detected = detected and detected.confidence >= 0.58 and detected.intervals
      local degree = progression[(bar % #progression) + 1]
      local length = math.min(bar_beats - 0.25, total_beats - start)
      for tone = 0, 2 do
        local pitch
        if use_detected then
          pitch = 60 + detected.root + octave * 12 + detected.intervals[tone + 1]
        else
          local chord_degree = degree + tone * 2
          local scale_octave = math.floor((chord_degree - 1) / 7)
          local scale_note = scale[((chord_degree - 1) % 7) + 1]
          pitch = 60 + root + octave * 12 + scale_note + scale_octave * 12
        end
        if pitch >= 0 and pitch <= 127 and length > 0 then
          local beat = start
          if time_spread > 0 then beat = beat + util.gauss(rng) * time_spread * 0.35 end
          local velocity = 72
          if velocity_spread > 0 then velocity = util.clamp(velocity + util.gauss(rng) * velocity_spread * 0.35, 1, 127) end
          events[#events + 1] = {
            beat = util.clamp(beat, 0, total_beats),
            pitch = pitch,
            velocity = math.floor(velocity + 0.5),
            length = length,
          }
        end
      end
    end
  end
  return events
end

return M
