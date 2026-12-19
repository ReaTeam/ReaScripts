-- @noindex

local M = {}

local PRESETS = {
  { id = 'metal_heavy', label = 'subgenre_metal_heavy', style = 'metal', density = 60, complexity = 55, accents = 65, ghost = false, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_thrash', label = 'subgenre_metal_thrash', style = 'metal', density = 84, complexity = 78, accents = 82, ghost = false, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_death', label = 'subgenre_metal_death', style = 'metal', density = 92, complexity = 90, accents = 88, ghost = true, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_doom', label = 'subgenre_metal_doom', style = 'metal', density = 38, complexity = 30, accents = 58, ghost = false, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'metal_black', label = 'subgenre_metal_black', style = 'metal', density = 76, complexity = 92, accents = 78, ghost = true, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_progressive', label = 'subgenre_metal_progressive', style = 'metal', density = 78, complexity = 96, accents = 80, ghost = true, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_nu', label = 'subgenre_metal_nu', style = 'metal', density = 72, complexity = 58, accents = 82, ghost = false, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'metal_djent', label = 'subgenre_metal_djent', style = 'metal', density = 88, complexity = 94, accents = 94, ghost = true, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_core', label = 'subgenre_metal_core', style = 'metal', density = 82, complexity = 76, accents = 90, ghost = true, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_power', label = 'subgenre_metal_power', style = 'metal', density = 78, complexity = 70, accents = 84, ghost = false, fills = true, double_kick = true, crash = true, swing = 0 },
  { id = 'metal_groove', label = 'subgenre_metal_groove', style = 'metal', density = 58, complexity = 48, accents = 88, ghost = false, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'metal_symphonic', label = 'subgenre_metal_symphonic', style = 'metal', density = 62, complexity = 58, accents = 78, ghost = false, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'metal_industrial', label = 'subgenre_metal_industrial', style = 'metal', density = 86, complexity = 44, accents = 76, ghost = false, fills = false, double_kick = false, crash = false, swing = 0 },
  { id = 'metal_sludge', label = 'subgenre_metal_sludge', style = 'metal', density = 36, complexity = 34, accents = 68, ghost = true, fills = false, double_kick = false, crash = false, swing = 0 },
  { id = 'rock_hard', label = 'subgenre_rock_hard', style = 'rock', density = 66, complexity = 58, accents = 72, ghost = false, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'rock_punk', label = 'subgenre_rock_punk', style = 'rock', density = 90, complexity = 78, accents = 65, ghost = false, fills = true, double_kick = false, crash = false, swing = 0 },
  { id = 'rock_alternative', label = 'subgenre_rock_alternative', style = 'rock', density = 65, complexity = 66, accents = 62, ghost = true, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'rock_blues', label = 'subgenre_rock_blues', style = 'rock', density = 46, complexity = 42, accents = 58, ghost = true, fills = false, double_kick = false, crash = false, swing = 8 },
  { id = 'pop_radio', label = 'subgenre_pop_radio', style = 'pop', density = 60, complexity = 48, accents = 48, ghost = false, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'pop_dance', label = 'subgenre_pop_dance', style = 'pop', density = 78, complexity = 66, accents = 40, ghost = false, fills = true, double_kick = false, crash = false, swing = 0 },
  { id = 'pop_indie', label = 'subgenre_pop_indie', style = 'pop', density = 56, complexity = 65, accents = 62, ghost = true, fills = true, double_kick = false, crash = true, swing = 0 },
  { id = 'pop_ballad', label = 'subgenre_pop_ballad', style = 'pop', density = 34, complexity = 28, accents = 42, ghost = false, fills = false, double_kick = false, crash = false, swing = 0 },
  { id = 'electronic_house', label = 'subgenre_electronic_house', style = 'electronic', density = 68, complexity = 48, accents = 45, ghost = false, fills = false, double_kick = false, crash = true, swing = 0 },
  { id = 'electronic_techno', label = 'subgenre_electronic_techno', style = 'electronic', density = 88, complexity = 67, accents = 52, ghost = false, fills = false, double_kick = false, crash = false, swing = 0 },
  { id = 'electronic_breakbeat', label = 'subgenre_electronic_breakbeat', style = 'electronic', density = 78, complexity = 82, accents = 65, ghost = true, fills = true, double_kick = false, crash = true, swing = 2 },
  { id = 'electronic_ambient', label = 'subgenre_electronic_ambient', style = 'electronic', density = 32, complexity = 38, accents = 28, ghost = false, fills = false, double_kick = false, crash = false, swing = 0 },
  { id = 'hiphop_boom_bap', label = 'subgenre_hiphop_boom_bap', style = 'hiphop', density = 54, complexity = 58, accents = 55, ghost = true, fills = true, double_kick = false, crash = false, swing = 6 },
  { id = 'hiphop_trap', label = 'subgenre_hiphop_trap', style = 'hiphop', density = 76, complexity = 78, accents = 48, ghost = true, fills = true, double_kick = false, crash = false, swing = 3 },
  { id = 'hiphop_lofi', label = 'subgenre_hiphop_lofi', style = 'hiphop', density = 42, complexity = 44, accents = 36, ghost = true, fills = false, double_kick = false, crash = false, swing = 11 },
  { id = 'jazz_swing', label = 'subgenre_jazz_swing', style = 'jazz', density = 58, complexity = 58, accents = 54, ghost = true, fills = true, double_kick = false, crash = false, swing = 12 },
  { id = 'jazz_bebop', label = 'subgenre_jazz_bebop', style = 'jazz', density = 82, complexity = 90, accents = 66, ghost = true, fills = true, double_kick = false, crash = false, swing = 10 },
  { id = 'jazz_fusion', label = 'subgenre_jazz_fusion', style = 'jazz', density = 75, complexity = 78, accents = 72, ghost = true, fills = true, double_kick = false, crash = true, swing = 4 },
  { id = 'jazz_shuffle', label = 'subgenre_jazz_shuffle', style = 'jazz', density = 64, complexity = 60, accents = 58, ghost = true, fills = true, double_kick = false, crash = false, swing = 18 },
}

local BY_ID = {}
for _, preset in ipairs(PRESETS) do BY_ID[preset.id] = preset end

function M.list()
  local out = {}
  for i, preset in ipairs(PRESETS) do out[i] = { id = preset.id, label = preset.label } end
  return out
end

function M.apply(drums, id)
  local preset = BY_ID[id]
  if not preset or type(drums) ~= 'table' then return false end
  for _, key in ipairs({ 'style', 'density', 'complexity', 'accents', 'ghost', 'fills', 'double_kick', 'crash', 'swing' }) do
    drums[key] = preset[key]
  end
  drums.subgenre_preset = id
  return true
end

return M
