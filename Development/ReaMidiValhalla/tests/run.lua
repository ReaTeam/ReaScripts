-- @noindex

local util = require('lib.util')
local dsp = require('lib.dsp')
local analyze = require('lib.analyze')
local patterns = require('lib.patterns')
local bass = require('lib.bass')
local keys = require('lib.keys')
local notemap = require('lib.notemap')
local settings = require('lib.settings')
local wav = require('lib.wav')
local groove_presets = require('lib.groove_presets')
local engine = require('lib.engine')
local i18n = require('lib.i18n')

local tests = {}
local passed, failed = 0, 0

local function test(name, fn)
  tests[#tests + 1] = { name = name, fn = fn }
end

local function fail(msg)
  error(msg or 'assertion failed', 2)
end

local function assert_true(v, msg)
  if not v then fail(msg) end
end

local function assert_eq(a, b, msg)
  if a ~= b then fail((msg or 'not equal') .. ': ' .. tostring(a) .. ' ~= ' .. tostring(b)) end
end

local function assert_near(a, b, tol, msg)
  if math.abs(a - b) > tol then
    fail((msg or 'not near') .. ': ' .. tostring(a) .. ' vs ' .. tostring(b) .. ' tol ' .. tostring(tol))
  end
end

local function make_click_track(rate, duration, bpm)
  local n = math.floor(rate * duration)
  local samples = {}
  for i = 1, n do samples[i] = 0 end
  local beat = 60 / bpm
  local rng = util.rng(12345)
  local t = 0
  local k = 0
  while t < duration - 0.02 do
    local idx = math.floor(t * rate) + 1
    local accent = (k % 4 == 0)
    local amp = accent and 0.9 or 0.55
    local freq = accent and 1800 or 900
    for j = 0, math.floor(0.03 * rate) - 1 do
      local tt = j / rate
      local env = math.exp(-tt * 90)
      local v = amp * env * (math.sin(2 * math.pi * freq * tt) + 0.4 * (rng() * 2 - 1))
      if idx + j <= n then samples[idx + j] = (samples[idx + j] or 0) + v end
    end
    t = t + beat
    k = k + 1
  end
  return { rate = rate, duration = duration, samples = samples, channels = 1 }
end

local function make_guitar_riff(rate, duration, bpm, silent_from, silent_to, opts)
  opts = opts or {}
  local n = math.floor(rate * duration)
  local samples = {}
  for i = 1, n do samples[i] = 0 end
  local eighth = 60 / bpm / 2
  local t = 0
  local k = 0
  local rng = util.rng(777)
  while t < duration - 0.05 do
    local in_silence = silent_from and silent_to and t >= silent_from and t < silent_to
    if not in_silence then
      local accent = (k % 4 == 0)
      local freq = opts.freq or 82.407
      local amp = accent and 0.65 or 0.42
      local dur = math.min(0.22, eighth * 0.95)
      local idx = math.floor(t * rate) + 1
      local length = math.floor(dur * rate)
      for j = 0, length - 1 do
        local tt = j / rate
        local env = math.min(1, tt * 250) * math.exp(-tt * 8)
        local h2 = accent and 0.35 or 0.12
        local h3 = accent and 0.2 or 0.05
        local v = amp * env * (
          math.sin(2 * math.pi * freq * tt) +
          h2 * math.sin(4 * math.pi * freq * tt) +
          h3 * math.sin(6 * math.pi * freq * tt)
        )
        v = v + (rng() * 2 - 1) * 0.006
        if opts.distorted then v = (2 / (1 + math.exp(-2 * v * 3.5)) - 1) * 0.8 end
        if idx + j <= n then samples[idx + j] = (samples[idx + j] or 0) + v end
      end
    end
    t = t + eighth
    k = k + 1
  end
  return { rate = rate, duration = duration, samples = samples, channels = 1 }
end

local function make_chord(rate, duration, freqs)
  local n = math.floor(rate * duration)
  local samples = {}
  for i = 1, n do
    local t = (i - 1) / rate
    local env = math.min(1, t * 200) * math.exp(-t * 2.5)
    local v = 0
    for _, f in ipairs(freqs) do
      v = v + 0.25 * math.sin(2 * math.pi * f * t)
    end
    samples[i] = v * env
  end
  return { rate = rate, duration = duration, samples = samples, channels = 1 }
end

local function write_wav(path, rate, samples)
  local n = #samples
  local data = {}
  for i = 1, n do
    data[i] = string.pack('<i2', math.max(-32768, math.min(32767, math.floor(samples[i] * 32767))))
  end
  local data_str = table.concat(data)
  local header = 'RIFF' .. string.pack('<I4', 36 + #data_str) .. 'WAVE'
    .. 'fmt ' .. string.pack('<I4I2I2I4I4I2I2', 16, 1, 1, rate, rate * 2, 2, 16)
    .. 'data' .. string.pack('<I4', #data_str)
  local f = assert(io.open(path, 'wb'))
  f:write(header, data_str)
  f:close()
end

test('settings defaults and roundtrip', function()
  local s = settings.defaults()
  assert_eq(s.live_update, false, 'live MIDI editing must default to off')
  assert_eq(s.drums.style, 'metal')
  local str = util.serialize(s)
  local back = util.deserialize(str)
  assert_true(type(back) == 'table')
  assert_eq(back.drums.density, s.drums.density)
  assert_eq(back.bass.min_note, s.bass.min_note)
  assert_eq(back.keys.enabled, s.keys.enabled)
  assert_eq(back.drums.test_variation, s.drums.test_variation)
  s.live_update = true
  back = util.deserialize(util.serialize(s))
  assert_eq(back.live_update, true, 'live MIDI editing setting did not roundtrip')
  s.presets = { Demo = { drums = { style = 'jazz' }, source = { tempo_mode = 'manual' } } }
  back = util.deserialize(util.serialize(s))
  assert_eq(back.presets.Demo.drums.style, 'jazz')
  assert_eq(back.presets.Demo.source.tempo_mode, 'manual')
end)

test('named settings presets save, load, and delete', function()
  local s = settings.defaults()
  s.drums.style = 'jazz'
  s.source.tempo_mode = 'manual'
  s.target_fx_drums = 'Drum instrument'
  assert_true(settings.save_preset(s, '  Live setup  '))
  s.drums.style = 'metal'
  s.source.tempo_mode = 'auto'
  s.target_fx_drums = ''
  assert_true(settings.load_preset(s, 'Live setup'))
  assert_eq(s.drums.style, 'jazz')
  assert_eq(s.source.tempo_mode, 'manual')
  assert_eq(s.target_fx_drums, 'Drum instrument')
  assert_true(not settings.save_preset(s, '  '), 'empty preset name accepted')
  assert_true(settings.delete_preset(s, 'Live setup'))
  assert_true(not settings.load_preset(s, 'Live setup'))
end)

test('settings migrate from the Riff Analyzer namespace', function()
  local previous_reaper = _G.reaper
  local stored = { RiffAnalyzer = { settings_v1 = util.serialize({ drums = { style = 'jazz' } }) } }
  _G.reaper = {
    GetExtState = function(section, key) return stored[section] and stored[section][key] or '' end,
    SetExtState = function(section, key, value) stored[section] = stored[section] or {}; stored[section][key] = value end,
  }
  local ok, err = pcall(function()
    local loaded = settings.load()
    assert_eq(loaded.drums.style, 'jazz')
    settings.save(loaded)
    assert_true(stored.ReaMidiValhalla and stored.ReaMidiValhalla.settings_v1, 'new namespace not written')
  end)
  _G.reaper = previous_reaper
  if not ok then error(err) end
end)

test('subgenre presets apply style and groove without replacing note map or humanize', function()
  local s = settings.defaults().drums
  s.map = 'custom-map'
  s.humanize_time = 17
  s.humanize_vel = 23
  assert_true(groove_presets.apply(s, 'metal_thrash'))
  assert_eq(s.style, 'metal')
  assert_eq(s.density, 84)
  assert_eq(s.subgenre_preset, 'metal_thrash')
  assert_eq(s.map, 'custom-map')
  assert_eq(s.humanize_time, 17)
  assert_eq(s.humanize_vel, 23)
  assert_true(groove_presets.apply(s, 'rock_blues'))
  assert_eq(s.style, 'rock')
  assert_eq(s.swing, 8)
  assert_true(not groove_presets.apply(s, 'not-a-preset'))
  assert_eq(#groove_presets.list(), 33)
  assert_true(groove_presets.apply(s, 'electronic_techno'))
  assert_eq(s.style, 'electronic')
  assert_eq(s.density, 88)
  for _, preset in ipairs(groove_presets.list()) do
    assert_true(i18n.t('ru', preset.label) ~= preset.label, 'missing Russian preset label: ' .. preset.id)
    assert_true(i18n.t('en', preset.label) ~= preset.label, 'missing English preset label: ' .. preset.id)
  end
end)

test('live editing finds tagged MIDI outputs for the selected source only', function()
  local previous_reaper = reaper
  local source_item = { guid = '{SOURCE}' }
  local parts = {
    { part = 'drums', track_name = 'ReaMidiValhalla — Drums', take_name = 'RMV Drums' },
    { part = 'bass', track_name = 'ReaMidiValhalla — Bass', take_name = 'RMV Bass' },
    { part = 'keys', track_name = 'ReaMidiValhalla — Keys', take_name = 'RMV Keys' },
  }
  local source_track = { name = 'Guitar', items = {}, tags = {} }
  local audio_item = {
    guid = '{SOURCE}', position = 10, length = 8,
    take = { name = 'Riff', midi = false, source = { channels = 2 } },
  }
  audio_item.track = source_track
  source_track.items[1] = audio_item
  local tracks = { source_track }
  for _, value in ipairs(parts) do
    local track = {
      name = value.track_name,
      tags = {
        Part = value.part,
        SourceGUID = '{SOURCE}',
        Batch = 'batch-1',
        VariationIndex = '2',
        VariationBaseSeed = '12345',
      },
      item = { position = 12, length = 4, take = { name = value.take_name, midi = true } },
    }
    track.index = #tracks
    track.item.track = track
    tracks[#tracks + 1] = track
  end
  local unrelated = {
    name = 'ReaMidiValhalla — Drums',
    tags = { Part = 'drums', SourceGUID = '{OTHER}', Batch = 'other' },
    item = { position = 12, length = 4, take = { name = 'RMV Drums', midi = true } },
  }
  unrelated.index = #tracks
  unrelated.item.track = unrelated
  tracks[#tracks + 1] = unrelated
  local selected_item
  reaper = {
    GetSetMediaItemInfo_String = function(item) return true, item.guid end,
    CountTracks = function() return #tracks end,
    GetTrack = function(_, index) return tracks[index + 1] end,
    CountSelectedMediaItems = function() return selected_item and 1 or 0 end,
    GetSelectedMediaItem = function() return selected_item end,
    GetSetMediaTrackInfo_String = function(track, key)
      if key == 'P_NAME' then return true, track.name end
      local tag = key:match('P_EXT:ReaMidiValhalla%.(.+)')
      return true, tag and track.tags[tag] or ''
    end,
    CountTrackMediaItems = function(track) return #(track.items or (track.item and { track.item } or {})) end,
    GetTrackMediaItem = function(track, index) return (track.items or { track.item })[index + 1] end,
    GetMediaItemInfo_Value = function(item, key) return key == 'D_POSITION' and item.position or item.length end,
    GetActiveTake = function(item) return item.take end,
    GetMediaItem_Track = function(item) return item.track end,
    GetMediaTrackInfo_Value = function(track, key) return key == 'IP_TRACKNUMBER' and ((track.index or 0) + 1) or 0 end,
    GetMediaItemTake_Source = function(take) return take.source end,
    GetMediaSourceNumChannels = function(source) return source.channels end,
    GetMediaItemTakeInfo_Value = function(take, key)
      if key == 'D_PLAYRATE' then return 1 end
      if key == 'B_PPITCH' or key == 'D_PITCH' or key == 'D_STARTOFFS' then return 0 end
      return 0
    end,
    TakeIsMIDI = function(take) return take.midi end,
    GetSetMediaItemTakeInfo_String = function(take) return true, take.name end,
  }
  local created, metadata = engine.find_outputs_for_source({
    item = source_item, track_index = 0, position = 10, length = 8,
  })
  assert_true(created ~= nil)
  assert_true(created.drums ~= nil and created.bass ~= nil and created.keys ~= nil)
  assert_eq(metadata.batch, 'batch-1')
  assert_eq(metadata.variation_index, 2)
  assert_eq(metadata.variation_base_seed, 12345)
  assert_eq(metadata.source_position, 12)
  assert_eq(metadata.source_length, 4)
  selected_item = tracks[2].item
  local selected_source = engine.get_source_for_selected_output()
  assert_true(selected_source ~= nil and selected_source.item == audio_item)
  assert_eq(selected_source.position, 12)
  assert_eq(selected_source.length, 4)
  local missing = engine.find_outputs_for_source({
    item = { guid = '{DIFFERENT}' }, track_index = 0, position = 12, length = 4,
  })
  assert_eq(missing, nil, 'outputs for a different source were adopted')
  for _, track in ipairs(tracks) do track.tags.SourceGUID = '' end
  local legacy = engine.find_outputs_for_source({
    item = source_item, track_index = 0, position = 10, length = 8,
  })
  assert_true(legacy ~= nil, 'legacy untagged ReaMidiValhalla tracks were not found')
  reaper = previous_reaper
end)

test('quantize and swing math', function()
  assert_near(dsp.quantize(1.13, 0.25, 1), 1.25, 1e-9)
  assert_near(dsp.quantize(1.13, 0.25, 0), 1.13, 1e-9)
  assert_near(dsp.swing_offset(0.5, 0.25, 100), 0, 1e-9)
  assert_near(dsp.swing_offset(0.25, 0.25, 100), 0.125, 1e-9)
end)

test('pitch yin detects E2', function()
  local rate = 11025
  local dur = 0.5
  local n = math.floor(rate * dur)
  local samples = {}
  for i = 1, n do
    local t = (i - 1) / rate
    local env = math.min(1, t * 200) * math.exp(-t * 2)
    samples[i] = 0.5 * env * (math.sin(2 * math.pi * 82.407 * t) + 0.3 * math.sin(4 * math.pi * 82.407 * t))
  end
  local f0, rms, clarity = dsp.pitch_yin(samples, rate, 0.02, 0.3, {})
  assert_true(f0 ~= nil, 'f0 nil')
  assert_near(f0, 82.407, 1.2)
  assert_true(clarity > 0.8, 'clarity too low: ' .. tostring(clarity))
end)

test('pitch yin detects A2', function()
  local rate = 11025
  local dur = 0.5
  local n = math.floor(rate * dur)
  local samples = {}
  for i = 1, n do
    local t = (i - 1) / rate
    local env = math.min(1, t * 200) * math.exp(-t * 2)
    samples[i] = 0.4 * env * math.sin(2 * math.pi * 110 * t)
  end
  local f0 = dsp.pitch_yin(samples, rate, 0.02, 0.3, {})
  assert_true(f0 ~= nil, 'f0 nil')
  assert_near(f0, 110, 1.5)
end)

test('bpm 90 detection', function()
  local sig = make_click_track(11025, 8, 90)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = nil, tempo_mode = 'detect', sensitivity = 55,
  })
  assert_true(a ~= nil, err)
  assert_near(a.bpm, 90, 1.0, 'bpm')
  assert_true(#a.onsets >= 10, 'too few onsets: ' .. #a.onsets)
end)

test('bpm 120 detection', function()
  local sig = make_click_track(11025, 8, 120)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    tempo_mode = 'detect', sensitivity = 55,
  })
  assert_true(a ~= nil, err)
  assert_near(a.bpm, 120, 1.0, 'bpm')
end)

test('bpm 150 detection', function()
  local sig = make_click_track(11025, 8, 150)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    tempo_mode = 'detect', sensitivity = 55,
  })
  assert_true(a ~= nil, err)
  assert_near(a.bpm, 150, 1.0, 'bpm')
end)

test('analysis groups chord estimates by selected meter', function()
  local sig = make_guitar_riff(11025, 8, 120)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, tempo_mode = 'project', bar_beats = 3,
  })
  assert_true(a ~= nil, err)
  assert_eq(a.bar_beats, 3)
  assert_eq(#a.chords, math.ceil(a.duration / a.beat_len / 3))
end)

test('project tempo is used when aligned', function()
  local sig = make_click_track(11025, 8, 120)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto', sensitivity = 55,
  })
  assert_true(a ~= nil, err)
  assert_eq(a.bpm_source, 'project')
  assert_near(a.bpm, 120, 0.001)
end)

test('detected tempo wins when project mismatched', function()
  local sig = make_click_track(11025, 8, 150)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto', sensitivity = 55,
  })
  assert_true(a ~= nil, err)
  assert_eq(a.bpm_source, 'detected')
  assert_near(a.bpm, 150, 1.5, 'bpm')
end)

test('guitar riff analysis and bass octave', function()
  local sig = make_guitar_riff(11025, 8, 120, 4.0, 5.0)
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto', sensitivity = 55,
  })
  assert_true(a ~= nil, err)
  assert_near(a.bpm, 120, 1.0, 'bpm')
  assert_true(#a.notes > 5, 'few notes')
  local s = settings.defaults().bass
  s.mode = 'auto'
  local ev = bass.generate(a, s)
  assert_true(#ev > 3, 'few bass events: ' .. #ev)
  local e = ev[1]
  assert_true(e.pitch >= s.min_note and e.pitch <= s.max_note, 'range')
  assert_true(e.pitch == 28 or e.pitch == 40, 'unexpected pitch ' .. tostring(e.pitch))
end)


test('keyboard generator creates in-key chords only in active bars', function()
  local sig = make_guitar_riff(11025, 6, 120)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  a.key_root = 0
  a.key_mode = 'major'
  local ev = keys.generate(a, settings.defaults().keys)
  assert_true(#ev >= 3, 'no keyboard notes')
  local scale = { [0] = true, [2] = true, [4] = true, [5] = true, [7] = true, [9] = true, [11] = true }
  for _, e in ipairs(ev) do
    assert_true(scale[e.pitch % 12], 'keyboard note outside detected scale')
    assert_true(e.length > 1, 'keyboard chord should sustain')
    assert_true(analyze.is_active(a, e.beat), 'keyboard chord in inactive bar')
  end
end)

test('humanize affects keyboard chord timing and velocity', function()
  local active = {}
  for cell = 0, 31 do active[cell] = true end
  local a = {
    duration = 4,
    beat_len = 0.5,
    key_root = 0,
    key_mode = 'major',
    activity = { cell = 0.25, active = active },
  }
  local plain_settings = settings.defaults().keys
  plain_settings.humanize_time = 0
  plain_settings.humanize_vel = 0
  plain_settings.variation_seed = 55
  local plain = keys.generate(a, plain_settings)
  local human_settings = settings.defaults().keys
  human_settings.humanize_time = 30
  human_settings.humanize_vel = 30
  human_settings.variation_seed = 55
  local human = keys.generate(a, human_settings)
  local changed = false
  for i = 1, math.min(#plain, #human) do
    assert_true(human[i].beat >= 0 and human[i].beat <= 8, 'humanized key beat out of bounds')
    assert_true(human[i].velocity >= 1 and human[i].velocity <= 127, 'humanized key velocity out of bounds')
    if math.abs(plain[i].beat - human[i].beat) > 1e-6 or plain[i].velocity ~= human[i].velocity then changed = true end
  end
  assert_true(changed, 'keyboard humanize had no effect')
end)

test('keyboard chord blocks follow 3/4 bar boundaries', function()
  local active = {}
  for cell = 0, 47 do active[cell] = true end
  local a = {
    duration = 6,
    beat_len = 0.5,
    bar_beats = 3,
    key_root = 0,
    key_mode = 'major',
    activity = { cell = 0.25, active = active },
  }
  local k = settings.defaults().keys
  k.humanize_time = 0
  k.humanize_vel = 0
  local events = keys.generate(a, k)
  local starts = {}
  for _, e in ipairs(events) do starts[string.format('%.2f', e.beat)] = true end
  for _, beat in ipairs({ 0, 3, 6, 9 }) do
    assert_true(starts[string.format('%.2f', beat)], 'no chord at 3/4 bar start ' .. beat)
  end
end)

test('test mode produces different drum arrangements for the same riff', function()
  local sig = make_guitar_riff(11025, 8, 120)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  local s = settings.defaults().drums
  s.test_variation = true
  s.variation_seed = 111
  local first = patterns.generate(a, s)
  s.variation_seed = 222
  local second = patterns.generate(a, s)
  local different = #first ~= #second
  for i = 1, math.min(#first, #second) do
    if first[i].art ~= second[i].art or math.abs(first[i].beat - second[i].beat) > 1e-6 then different = true; break end
  end
  assert_true(different, 'test variation reused the same drum arrangement')
end)

test('all drum styles produce valid distinct patterns', function()
  local active = {}
  for cell = 0, 31 do active[cell] = true end
  local a = {
    duration = 8,
    beat_len = 0.5,
    key_root = 0,
    onsets = { {}, {}, {}, {} },
    notes = {},
    activity = { cell = 0.25, active = active },
  }
  local styles = { 'metal', 'rock', 'pop', 'electronic', 'hiphop', 'jazz' }
  local signatures = {}
  for _, style in ipairs(styles) do
    local s = settings.defaults().drums
    s.style = style
    s.density = 70
    s.complexity = 75
    s.accents = 0
    s.fills = false
    s.crash = false
    s.double_kick = false
    s.humanize_time = 0
    s.humanize_vel = 0
    s.user_maps = {}
    s.variation_seed = 1234
    local events = patterns.generate(a, s)
    assert_true(#events > 0, style .. ' generated no events')
    local parts = {}
    for _, e in ipairs(events) do
      assert_true(e.beat >= 0 and e.beat <= 16, style .. ' beat out of bounds')
      assert_true(e.pitch >= 0 and e.pitch <= 127, style .. ' pitch out of bounds')
      parts[#parts + 1] = string.format('%s@%.2f', e.art, e.beat)
    end
    signatures[style] = table.concat(parts, ',')
  end
  for i = 1, #styles do
    for j = i + 1, #styles do
      assert_true(signatures[styles[i]] ~= signatures[styles[j]], styles[i] .. ' and ' .. styles[j] .. ' patterns match')
    end
  end
end)

test('3/4 meter resets drum patterns every three beats', function()
  local active = {}
  for cell = 0, 47 do active[cell] = true end
  local a = {
    duration = 6,
    beat_len = 0.5,
    key_root = 0,
    onsets = { {}, {}, {}, {} },
    notes = {},
    activity = { cell = 0.25, active = active },
  }
  local s = settings.defaults().drums
  s.style = 'pop'
  s.meter = '3/4'
  s.accents = 0
  s.fills = false
  s.crash = false
  s.humanize_time = 0
  s.humanize_vel = 0
  s.user_maps = {}
  local events = patterns.generate(a, s)
  local kicks_at = {}
  for _, e in ipairs(events) do
    assert_true(e.beat >= 0 and e.beat <= 12, '3/4 event outside item')
    if e.art == 'kick' then kicks_at[string.format('%.2f', e.beat)] = true end
  end
  for _, beat in ipairs({ 0, 3, 6, 9 }) do
    assert_true(kicks_at[string.format('%.2f', beat)], 'no kick at 3/4 bar start ' .. beat)
  end
end)

test('drum styles keep their defining groove', function()
  local active = {}
  for cell = 0, 15 do active[cell] = true end
  local a = {
    duration = 4,
    beat_len = 0.5,
    key_root = 0,
    onsets = { {}, {}, {}, {} },
    notes = {},
    activity = { cell = 0.25, active = active },
  }
  local function events_for(style)
    local s = settings.defaults().drums
    s.style = style
    s.density = 70
    s.complexity = 75
    s.accents = 0
    s.fills = false
    s.crash = false
    s.double_kick = false
    s.humanize_time = 0
    s.humanize_vel = 0
    s.user_maps = {}
    return patterns.generate(a, s)
  end
  local function has(events, art, beat)
    for _, e in ipairs(events) do
      if e.art == art and math.abs(e.beat - beat) < 1e-6 then return true end
    end
    return false
  end
  local electronic = events_for('electronic')
  for _, beat in ipairs({ 0, 1, 2, 3 }) do assert_true(has(electronic, 'kick', beat), 'electronic four-on-floor at ' .. beat) end
  local hiphop = events_for('hiphop')
  assert_true(has(hiphop, 'snare', 2), 'hip-hop half-time snare')
  local jazz = events_for('jazz')
  assert_true(has(jazz, 'ride', 0), 'jazz ride time')
  local pop = events_for('pop')
  assert_true(has(pop, 'snare', 1) and has(pop, 'snare', 3), 'pop backbeat')
end)

test('all drum styles change across four consecutive groove variations', function()
  local active = {}
  for cell = 0, 15 do active[cell] = true end
  local a = {
    duration = 2,
    beat_len = 0.5,
    key_root = 0,
    onsets = { {}, {}, {}, {} },
    notes = {},
    activity = { cell = 0.25, active = active },
  }
  for _, style in ipairs({ 'metal', 'rock', 'pop', 'electronic', 'hiphop', 'jazz' }) do
    local seen = {}
    for variation = 0, 3 do
      local s = settings.defaults().drums
      s.style = style
      s.variation_index = variation
      s.variation_seed = 903
      s.density = 75
      s.complexity = 75
      s.accents = 0
      s.fills = false
      s.crash = false
      s.double_kick = false
      s.humanize_time = 0
      s.humanize_vel = 0
      s.user_maps = {}
      local parts = {}
      for _, e in ipairs(patterns.generate(a, s)) do
        parts[#parts + 1] = string.format('%s@%.2f', e.art, e.beat)
      end
      local signature = table.concat(parts, ',')
      assert_true(signature ~= '', style .. ' variation ' .. variation .. ' is empty')
      assert_true(not seen[signature], style .. ' reused variation ' .. variation)
      seen[signature] = true
    end
  end
end)

test('four variations remain different on a sparse quarter-note riff', function()
  local active = { [0] = true, [4] = true, [8] = true, [12] = true }
  local a = {
    duration = 2,
    beat_len = 0.5,
    key_root = 0,
    onsets = { {}, {}, {}, {} },
    notes = {},
    activity = { cell = 0.25, active = active },
  }
  for _, style in ipairs({ 'metal', 'rock', 'pop', 'electronic', 'hiphop', 'jazz' }) do
    local seen = {}
    for variation = 0, 3 do
      local s = settings.defaults().drums
      s.style = style
      s.variation_index = variation
      s.variation_seed = 145
      s.density = 75
      s.complexity = 75
      s.accents = 0
      s.fills = false
      s.crash = false
      s.double_kick = false
      s.humanize_time = 0
      s.humanize_vel = 0
      s.user_maps = {}
      local parts = {}
      for _, e in ipairs(patterns.generate(a, s)) do
        parts[#parts + 1] = string.format('%s@%.2f', e.art, e.beat)
      end
      local signature = table.concat(parts, ',')
      assert_true(signature ~= '', style .. ' generated no events')
      assert_true(not seen[signature], style .. ' repeated a sparse-riff variation ' .. variation)
      seen[signature] = true
    end
  end
end)

test('humanize changes timing and velocity in every drum style', function()
  local active = {}
  for cell = 0, 15 do active[cell] = true end
  local a = {
    duration = 2,
    beat_len = 0.5,
    key_root = 0,
    onsets = { {}, {}, {}, {} },
    notes = {},
    activity = { cell = 0.25, active = active },
  }
  for _, style in ipairs({ 'metal', 'rock', 'pop', 'electronic', 'hiphop', 'jazz' }) do
    local base = settings.defaults().drums
    base.style = style
    base.accents = 0
    base.fills = false
    base.crash = false
    base.double_kick = false
    base.user_maps = {}
    base.variation_seed = 556
    base.humanize_time = 0
    base.humanize_vel = 0
    local plain = patterns.generate(a, base)
    local human = settings.defaults().drums
    for k, v in pairs(base) do human[k] = v end
    human.humanize_time = 20
    human.humanize_vel = 18
    local varied = patterns.generate(a, human)
    local changed = false
    for i = 1, math.min(#plain, #varied) do
      if math.abs(plain[i].beat - varied[i].beat) > 1e-6 or plain[i].velocity ~= varied[i].velocity then
        changed = true
        break
      end
    end
    assert_true(changed, 'humanize had no effect for ' .. style)
  end
end)

test('distorted guitar gives similar onsets', function()
  local clean = make_guitar_riff(11025, 6, 120, nil, nil, {})
  local dist = make_guitar_riff(11025, 6, 120, nil, nil, { distorted = true })
  local a1 = assert(analyze.analyze_samples(clean.samples, clean.rate, { tempo_mode = 'detect', project_bpm = nil }))
  local a2 = assert(analyze.analyze_samples(dist.samples, dist.rate, { tempo_mode = 'detect', project_bpm = nil }))
  local diff = math.abs(#a1.onsets - #a2.onsets) / math.max(1, #a1.onsets)
  assert_true(diff <= 0.1, 'onset difference ' .. diff)
  assert_near(a1.bpm, a2.bpm, 1.5, 'bpm difference')
end)

test('chord root detected as bass', function()
  local sig = make_chord(11025, 3, { 82.407, 123.471, 164.814 })
  local a, err = analyze.analyze_samples(sig.samples, sig.rate, {
    tempo_mode = 'detect', sensitivity = 45,
  })
  assert_true(a ~= nil, err)
  assert_true(#a.notes > 0, 'no notes')
  local top = a.notes[1]
  assert_true(top.midi ~= nil, 'no pitch')
  local ok_pitch = (math.abs(top.midi - 40) <= 1.0) or (math.abs(top.midi - 28) <= 1.0)
  assert_true(ok_pitch, 'chord root midi: ' .. tostring(top.midi))
  local s = settings.defaults().bass
  local ev = bass.generate(a, s)
  assert_true(#ev > 0, 'no bass events')
  local pc = ev[1].pitch % 12
  assert_eq(pc, 4, 'bass root pitch class')
end)

test('activity and silence gating', function()
  local sig = make_guitar_riff(11025, 8, 120, 4.0, 5.0)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  assert_true(analyze.is_active(a, 0.0), 'start should be active')
  assert_true(not analyze.is_active(a, 4.5 / a.beat_len), 'middle should be silent')
  local s = settings.defaults().drums
  s.user_maps = {}
  local ev = patterns.generate(a, s)
  local in_silence = 0
  for _, e in ipairs(ev) do
    local t = e.beat * a.beat_len
    if t > 4.15 and t < 4.85 then in_silence = in_silence + 1 end
  end
  assert_eq(in_silence, 0, 'hits in silence')
end)

test('density increases event count', function()
  local sig = make_guitar_riff(11025, 8, 120)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  local low = settings.defaults().drums
  low.density = 10
  low.user_maps = {}
  local high = settings.defaults().drums
  high.density = 90
  high.user_maps = {}
  local e1 = patterns.generate(a, low)
  local e2 = patterns.generate(a, high)
  assert_true(#e1 > 0 and #e2 > 0, 'empty patterns')
  assert_true(#e2 > #e1, 'density not increasing: ' .. #e1 .. ' -> ' .. #e2)
end)

test('note map override applies to kicks', function()
  local sig = make_guitar_riff(11025, 6, 120)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  local s = settings.defaults().drums
  s.user_maps = { gm = { kick = 35 } }
  local ev = patterns.generate(a, s)
  local kicks = 0
  for _, e in ipairs(ev) do
    if e.art == 'kick' then
      kicks = kicks + 1
      assert_eq(e.pitch, 35, 'kick pitch')
    end
  end
  assert_true(kicks > 0, 'no kicks')
end)

test('pattern generation is deterministic', function()
  local sig = make_guitar_riff(11025, 6, 120)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  local s = settings.defaults().drums
  s.user_maps = {}
  local e1 = patterns.generate(a, s)
  local e2 = patterns.generate(a, s)
  assert_eq(#e1, #e2)
  for i = 1, #e1 do
    assert_eq(e1[i].art, e2[i].art)
    assert_near(e1[i].beat, e2[i].beat, 1e-9)
  end
end)

test('humanize keeps events valid', function()
  local sig = make_guitar_riff(11025, 6, 120)
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  local s = settings.defaults().drums
  s.humanize_time = 12
  s.humanize_vel = 20
  s.user_maps = {}
  local ev = patterns.generate(a, s)
  local total = a.duration / a.beat_len
  for _, e in ipairs(ev) do
    assert_true(e.beat >= 0 and e.beat <= total + 1e-6, 'beat bounds')
    assert_true(e.velocity >= 1 and e.velocity <= 127, 'velocity bounds')
    assert_true(e.pitch >= 0 and e.pitch <= 127, 'pitch bounds')
  end
end)

test('bass key root mode', function()
  local sig = make_guitar_riff(11025, 6, 120, nil, nil, {})
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 120, project_phase = 0, tempo_mode = 'auto',
  }))
  local s = settings.defaults().bass
  s.mode = 'root'
  s.key_mode = 'override'
  s.key_root = 4
  local ev = bass.generate(a, s)
  assert_true(#ev > 0, 'no bass')
  for _, e in ipairs(ev) do
    assert_eq(e.pitch % 12, 4, 'root pitch class')
  end
end)

test('wav read and resample', function()
  local path = '/tmp/rmv_test.wav'
  local rate = 8000
  local samples = {}
  for i = 1, rate do samples[i] = 0.5 * math.sin(2 * math.pi * 440 * (i - 1) / rate) end
  write_wav(path, rate, samples)
  local info = assert(wav.info(path))
  assert_eq(info.sample_rate, 8000)
  assert_eq(info.channels, 1)
  local w = assert(wav.read(path, 4000))
  assert_eq(w.rate, 4000)
  assert_near(w.duration, 1.0, 0.01)
  local peak = 0
  for _, v in ipairs(w.samples) do if math.abs(v) > peak then peak = math.abs(v) end end
  assert_near(peak, 0.5, 0.03, 'wav peak')
  os.remove(path)
end)

test('notemap fallback and override', function()
  local um = {}
  assert_eq(notemap.note('gm', 'kick', um), 36)
  assert_true(notemap.set_user_note(um, 'gm', 'kick', 35))
  assert_eq(notemap.note('gm', 'kick', um), 35)
  notemap.clear_user_note(um, 'gm', 'kick')
  assert_eq(notemap.note('gm', 'kick', um), 36)
  assert_true(notemap.is_verified('gm'))
  assert_true(not notemap.is_verified('odeholm'))
end)

test('analysis performance under 3s on 10s audio', function()
  local sig = make_guitar_riff(11025, 10, 140)
  local t0 = os.clock()
  local a = assert(analyze.analyze_samples(sig.samples, sig.rate, {
    project_bpm = 140, project_phase = 0, tempo_mode = 'auto',
  }))
  local elapsed = os.clock() - t0
  assert_true(a ~= nil)
  assert_true(elapsed < 3.0, 'analysis took ' .. string.format('%.2f', elapsed) .. 's')
  print(string.format('    benchmark: %.2fs, onsets=%d, notes=%d', elapsed, #a.onsets, #a.notes))
end)

test('playrate-aware reading preserves audible tempo', function()
  local previous = _G.reaper
  local clicks = {}
  _G.reaper = {
    new_array = function(n) return {} end,
    CreateTakeAudioAccessor = function() return {} end,
    DestroyAudioAccessor = function() end,
    AudioAccessorValidateState = function() return false end,
    GetAudioAccessorSamples = function(_, rate, ch, starttime, count, buf)
      for i = 0, count - 1 do
        local t = starttime + i / rate
        local phase = t % 0.5
        local v = phase < 0.008 and 0.9 or 0
        for c = 0, ch - 1 do buf[i * ch + c + 1] = v end
      end
      return 1
    end,
  }
  local ok, result, err = pcall(function()
    local engine = require('lib.engine')
    local src = {
      take = {},
      channels = 1,
      length = 4 / 3,
      playrate = 1.5,
      startoffs = 0,
      position = 0,
      preserve_pitch = true,
      pitch = 0,
    }
    local samples, rerr, rate = engine.read_take_audio(src, 11025)
    assert_true(samples ~= nil, tostring(rerr))
    assert_true(rate ~= nil)
    local a = assert(analyze.analyze_samples(samples, rate, {
      project_bpm = nil,
      project_phase = 0,
      tempo_mode = 'detect',
      max_pitch_notes = 100,
    }))
    return a
  end)
  _G.reaper = previous
  if not ok then error(result) end
  assert_near(result.bpm, 180, 12, 'audible bpm')
end)

test('pitch offset matches playrate and preserve flag', function()
  local engine = require('lib.engine')
  assert_near(engine.pitch_offset({ playrate = 2, preserve_pitch = true, pitch = 0 }), -12, 1e-6)
  assert_near(engine.pitch_offset({ playrate = 0.5, preserve_pitch = true, pitch = 0 }), 12, 1e-6)
  assert_near(engine.pitch_offset({ playrate = 2, preserve_pitch = false, pitch = 0 }), 0, 1e-6)
  assert_near(engine.pitch_offset({ playrate = 2, preserve_pitch = false, pitch = 3 }), 3, 1e-6)
end)

local function run()
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if ok then
      passed = passed + 1
      print('PASS  ' .. t.name)
    else
      failed = failed + 1
      print('FAIL  ' .. t.name)
      print('      ' .. tostring(err))
    end
  end
  print(string.format('\n%d passed, %d failed, %d total', passed, failed, #tests))
  if failed > 0 then os.exit(1) end
end

run()
