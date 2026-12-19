-- @noindex

local M = {}

M.drum_order = {
  'kick', 'snare', 'sidestick', 'clap', 'hat_closed', 'hat_open', 'ride',
  'ride_bell', 'crash', 'china', 'splash', 'tom_low', 'tom_mid', 'tom_high',
  'ghost_snare',
}

M.bass_order = { 'sustain', 'keyswitch' }

local GM = {
  kick = 36,
  snare = 38,
  sidestick = 37,
  clap = 39,
  hat_closed = 42,
  hat_open = 46,
  ride = 51,
  ride_bell = 53,
  crash = 49,
  china = 52,
  splash = 55,
  tom_low = 45,
  tom_mid = 47,
  tom_high = 50,
  ghost_snare = 38,
}

local PRESETS = {
  gm = {
    label = 'GM',
    kind = 'drums',
    verified = true,
    notes = GM,
    description = 'General MIDI',
  },
  odeholm = {
    label = 'Odeholm Drums',
    kind = 'drums',
    verified = false,
    notes = GM,
    description = 'Default GM values, unverified',
  },
  mario2 = {
    label = 'Mario Duplantier II',
    kind = 'drums',
    verified = false,
    notes = GM,
    description = 'Default GM values, unverified',
  },
  gm_bass = {
    label = 'GM Bass',
    kind = 'bass',
    verified = true,
    notes = { sustain = nil, keyswitch = nil },
    description = 'Chromatic bass notes, no keyswitch',
  },
}

local DRUM_PRESETS = { 'gm', 'odeholm', 'mario2' }
local BASS_PRESETS = { 'gm_bass' }

function M.get(name)
  return PRESETS[name] or PRESETS.gm
end

function M.preset_list(kind)
  local names = kind == 'bass' and BASS_PRESETS or DRUM_PRESETS
  local out = {}
  for i, n in ipairs(names) do
    out[i] = { id = n, label = PRESETS[n].label, verified = PRESETS[n].verified, kind = PRESETS[n].kind }
  end
  return out
end

function M.preset_ids(kind)
  return kind == 'bass' and BASS_PRESETS or DRUM_PRESETS
end

function M.note(preset_name, articulation, user_maps)
  local preset = PRESETS[preset_name]
  if not preset then return nil end
  local user = user_maps and user_maps[preset_name]
  if user and user[articulation] ~= nil then
    local n = tonumber(user[articulation])
    if n and n >= 0 and n <= 127 then return math.floor(n) end
  end
  local n = preset.notes[articulation]
  if n == nil then return nil end
  return n
end

function M.set_user_note(user_maps, preset_name, articulation, note)
  if not user_maps then return false, 'no user maps' end
  if not PRESETS[preset_name] then return false, 'unknown preset' end
  note = tonumber(note)
  if not note or note < 0 or note > 127 then return false, 'bad note' end
  user_maps[preset_name] = user_maps[preset_name] or {}
  user_maps[preset_name][articulation] = math.floor(note)
  return true
end

function M.clear_user_note(user_maps, preset_name, articulation)
  if user_maps and user_maps[preset_name] then
    user_maps[preset_name][articulation] = nil
    if next(user_maps[preset_name]) == nil then user_maps[preset_name] = nil end
  end
end

function M.reset_user(user_maps, preset_name)
  if user_maps then user_maps[preset_name] = nil end
end

function M.has_user_overrides(user_maps, preset_name)
  return user_maps and user_maps[preset_name] ~= nil and next(user_maps[preset_name]) ~= nil
end

function M.is_verified(preset_name)
  local p = PRESETS[preset_name]
  return p ~= nil and p.verified == true
end

function M.label(preset_name)
  local p = PRESETS[preset_name]
  return p and p.label or preset_name
end

function M.articulations(kind)
  return kind == 'bass' and M.bass_order or M.drum_order
end

function M.bass_preset()
  return 'gm_bass'
end

return M
