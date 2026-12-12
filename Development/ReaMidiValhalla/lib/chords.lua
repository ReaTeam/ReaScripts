-- @noindex

local util = require('lib.util')

local M = {}
local QUALITIES = {
  { name = 'major', suffix = '', intervals = { 0, 4, 7 } },
  { name = 'minor', suffix = 'm', intervals = { 0, 3, 7 } },
}

function M.detect(notes, duration, beat_len, bar_beats)
  bar_beats = bar_beats or 4
  local bars = math.max(1, math.ceil((duration or 0) / math.max(beat_len or 0, 1e-6) / bar_beats))
  local result = {}
  for bar = 0, bars - 1 do
    local histogram, total, unique = {}, 0, 0
    for _, note in ipairs(notes or {}) do
      if note.midi and note.clarity >= 0.55 and math.floor(note.beat / bar_beats) == bar then
        local pc = math.floor(note.midi + 0.5) % 12
        local weight = math.max(0.01, (note.strength or 0.5) * note.clarity)
        if not histogram[pc] then histogram[pc] = 0; unique = unique + 1 end
        histogram[pc] = histogram[pc] + weight
        total = total + weight
      end
    end

    local best
    if unique >= 2 and total > 0 then
      for root = 0, 11 do
        for _, quality in ipairs(QUALITIES) do
          local in_chord, coverage = 0, 0
          for _, interval in ipairs(quality.intervals) do
            local weight = histogram[(root + interval) % 12] or 0
            in_chord = in_chord + weight
            if weight > 0 then coverage = coverage + 1 end
          end
          local score = 0.6 * (in_chord / total) + 0.4 * (coverage / 3)
          if not best or score > best.confidence then
            best = {
              root = root,
              quality = quality.name,
              intervals = quality.intervals,
              confidence = score,
              symbol = util.pitch_class_name(root) .. quality.suffix,
            }
          end
        end
      end
    end
    if best and best.confidence < 0.58 then best = nil end
    result[bar + 1] = best or false
  end
  return result
end

return M
