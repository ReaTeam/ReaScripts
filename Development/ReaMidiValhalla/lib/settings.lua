-- @noindex

local util = require('lib.util')

local M = {}

local SECTION = 'ReaMidiValhalla'
local LEGACY_SECTION = 'RiffAnalyzer'
local KEY = 'settings_v1'

function M.defaults()
  return {
    version = 1,
    lang = 'ru',
    source = {
      input = 'auto',
      sensitivity = 55,
      tempo = 'auto',
      tempo_mode = 'auto',
      manual_bpm = 120,
      phase_offset = 0,
      use_time_selection = false,
    },
    drums = {
      enabled = true,
      style = 'metal',
      subgenre_preset = '',
      meter = '4/4',
      density = 60,
      complexity = 60,
      accents = 60,
      ghost = false,
      fills = true,
      double_kick = true,
      crash = true,
      swing = 0,
      quantize = 100,
      humanize_time = 4,
      humanize_vel = 8,
      map = 'gm',
      test_variation = false,
    },
    bass = {
      enabled = true,
      mode = 'auto',
      octave = 1,
      min_note = 28,
      max_note = 55,
      key_mode = 'auto',
      key_root = 0,
      scale = 'minor',
      follow = 85,
      quantize = 100,
      humanize_time = 3,
      humanize_vel = 6,
      map = 'gm_bass',
    },
    keys = {
      enabled = false,
      octave = 0,
      humanize_time = 2,
      humanize_vel = 4,
    },
    target_fx = '',
    target_fx_display = '',
    target_fx_drums = '',
    target_fx_drums_display = '',
    target_fx_bass = '',
    target_fx_bass_display = '',
    user_maps = {},
    presets = {},
    live_update = false,
  }
end

local memory = nil

local function read_raw()
  if reaper and reaper.GetExtState then
    local s = reaper.GetExtState(SECTION, KEY)
    if (not s or s == '') and LEGACY_SECTION then
      s = reaper.GetExtState(LEGACY_SECTION, KEY)
    end
    if s and s ~= '' then return s end
  end
  return memory
end

local function write_raw(s)
  memory = s
  if reaper and reaper.SetExtState then
    reaper.SetExtState(SECTION, KEY, s, true)
  end
end

function M.load()
  local d = M.defaults()
  local raw = read_raw()
  if raw then
    local v = util.deserialize(raw)
    if type(v) == 'table' then
      util.merge(d, v)
    end
  end
  if type(d.user_maps) ~= 'table' then d.user_maps = {} end
  if type(d.presets) ~= 'table' then d.presets = {} end
  return d
end

function M.save(settings)
  write_raw(util.serialize(settings))
end

function M.save_preset(settings, name)
  name = tostring(name or ''):gsub('^%s+', ''):gsub('%s+$', '')
  if name == '' then return false end
  settings.presets = settings.presets or {}
  settings.presets[name] = {
    source = util.copy(settings.source),
    drums = util.copy(settings.drums),
    bass = util.copy(settings.bass),
    keys = util.copy(settings.keys),
    user_maps = util.copy(settings.user_maps),
    target_fx_drums = settings.target_fx_drums,
    target_fx_drums_display = settings.target_fx_drums_display,
    target_fx_bass = settings.target_fx_bass,
    target_fx_bass_display = settings.target_fx_bass_display,
  }
  return true, name
end

function M.load_preset(settings, name)
  local preset = settings.presets and settings.presets[name]
  if type(preset) ~= 'table' then return false end
  for _, key in ipairs({ 'source', 'drums', 'bass', 'keys', 'user_maps' }) do
    if preset[key] ~= nil then settings[key] = util.copy(preset[key]) end
  end
  for _, key in ipairs({ 'target_fx_drums', 'target_fx_drums_display', 'target_fx_bass', 'target_fx_bass_display' }) do
    settings[key] = preset[key] or ''
  end
  return true
end

function M.delete_preset(settings, name)
  if not settings.presets or settings.presets[name] == nil then return false end
  settings.presets[name] = nil
  return true
end

function M.reset()
  local d = M.defaults()
  M.save(d)
  return d
end

function M.set_memory(settings)
  memory = util.serialize(settings)
end

function M.get_memory()
  return memory
end

return M
