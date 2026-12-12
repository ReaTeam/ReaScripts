-- @noindex

local util = require('lib.util')
local dsp = require('lib.dsp')
local chords = require('lib.chords')

local M = {}

function M.build_activity(f, duration, bpm)
  local cell = 0.25
  local beat_len = 60 / bpm
  local cell_sec = beat_len * cell
  local n_cells = math.max(1, math.ceil(duration / cell_sec))
  local env_rate = f.rate / f.hop
  local cells = {}
  local max_db = -120
  for c = 0, n_cells - 1 do
    local t0 = c * cell_sec
    local t1 = math.min(duration, t0 + cell_sec)
    local a = math.floor(t0 * env_rate) + 1
    local b = math.min(#f.rms, math.floor(t1 * env_rate) + 1)
    local mx = 0
    for i = a, b do if f.rms[i] > mx then mx = f.rms[i] end end
    local db = util.db(mx)
    cells[c] = db
    if db > max_db then max_db = db end
  end
  local threshold = math.max(-52, max_db - 30)
  local active = {}
  local active_count = 0
  for c = 0, n_cells - 1 do
    if cells[c] >= threshold then
      active[c] = true
      active_count = active_count + 1
    end
  end
  return {
    cell = cell,
    count = n_cells,
    db = cells,
    active = active,
    active_count = active_count,
    max_db = max_db,
    threshold_db = threshold,
  }
end

function M.is_active(analysis, beat)
  local cell = analysis.activity and analysis.activity.cell or 0.25
  local idx = math.floor(beat / cell + 0.5)
  if idx < 0 then return false end
  return analysis.activity.active[idx] == true
end

function M.pick_tempo(odf, f, opts)
  local detected, det_conf = dsp.estimate_bpm(odf, f.rate, f.hop, {
    fallback = opts.project_bpm or 120,
    min_bpm = 50,
    max_bpm = 240,
  })
  local project = opts.project_bpm
  local mode = opts.tempo_mode or 'auto'
  local project_phase = opts.project_phase or 0
  local onsets = opts.onsets or {}
  local det_phase = dsp.estimate_phase(onsets, detected, 0.25)
  local align_det = dsp.grid_alignment(odf, f.rate, f.hop, detected, det_phase, 0.25)
  local align_proj = project and dsp.grid_alignment(odf, f.rate, f.hop, project, project_phase, 0.25) or 0
  local det_fit = 0.6 * dsp.grid_fit(onsets, detected, 0.25) + 0.4 * dsp.grid_fit(onsets, detected, 0.5)
  local proj_fit = project and (0.6 * dsp.grid_fit(onsets, project, 0.25) + 0.4 * dsp.grid_fit(onsets, project, 0.5)) or 0
  local bpm, source, phase, conf = detected, 'detected', det_phase, det_conf
  local project_conf = math.min(1, math.max(proj_fit * 2, 0.4))
  if mode == 'project' and project then
    bpm, source, phase, conf = project, 'project', project_phase, project_conf
  elseif mode == 'auto' and project then
    local ratio = detected / project
    local close = math.abs(ratio - 1) < 0.04
    local half = math.abs(ratio - 0.5) < 0.06
    local double = math.abs(ratio - 2) < 0.06
    if close then
      bpm, source, phase, conf = project, 'project', project_phase, project_conf
    elseif (half or double) and proj_fit >= det_fit * 0.7 then
      bpm, source, phase, conf = project, 'project', project_phase, project_conf
    elseif det_fit > proj_fit * 1.25 then
      bpm, source, phase, conf = detected, 'detected', det_phase, det_conf
    else
      bpm, source, phase, conf = project, 'project', project_phase, project_conf
    end
  elseif mode == 'detect' then
    bpm, source, phase, conf = detected, 'detected', det_phase, det_conf
  elseif mode == 'manual' then
    bpm = math.max(50, math.min(240, tonumber(opts.manual_bpm) or project or 120))
    source, phase, conf = 'manual', det_phase, det_conf
  end
  phase = (phase or 0) + (tonumber(opts.phase_offset) or 0)
  return {
    bpm = bpm,
    detected = detected,
    detected_confidence = det_conf,
    project = project,
    source = source,
    phase = phase,
    detected_phase = det_phase,
    align_detected = align_det,
    align_project = align_proj,
    fit_detected = det_fit,
    fit_project = proj_fit,
    confidence = math.max(0, math.min(1, conf or 0)),
  }
end

function M.analyze_samples(samples, rate, opts)
  opts = opts or {}
  local t_start = os.clock()
  local pitch_offset = opts.pitch_offset or 0
  local pitch_lag_scale = opts.pitch_lag_scale or 1
  local n = #samples
  local progress = opts.progress
  if n < math.floor(rate * 0.05) then return nil, 'audio too short' end
  local f = dsp.compute_features(samples, rate)
  if progress then progress(0.1) end
  local odf = dsp.onset_envelope(f)
  local onsets = dsp.detect_onsets(odf, f, {
    sensitivity = opts.sensitivity or 55,
    input = opts.input or 'auto',
  })
  if progress then progress(0.45) end
  local duration = n / rate
  local tempo = M.pick_tempo(odf, f, {
    project_bpm = opts.project_bpm,
    project_phase = opts.project_phase,
    tempo_mode = opts.tempo_mode or 'auto',
    manual_bpm = opts.manual_bpm,
    phase_offset = opts.phase_offset,
    onsets = onsets,
  })
  local bpm = tempo.bpm
  local beat_len = 60 / bpm
  local bar_beats = opts.bar_beats == 3 and 3 or 4
  local activity = M.build_activity(f, duration, bpm)
  if activity.max_db < -70 then return nil, 'audio is silent' end
  if progress then progress(0.55) end

  local notes = {}
  local max_notes = opts.max_pitch_notes or 500
  local step = 1
  if #onsets > max_notes then step = math.ceil(#onsets / max_notes) end
  local pitch_count = 0
  for i = 1, #onsets, step do
    local o = onsets[i]
    local start = o.time + 0.02
    if start < duration then
      local f0, rms, clarity = dsp.pitch_yin(samples, rate, start, 0.12, {
        min_rms = 0.0015,
        maxlag = math.max(8, math.floor(160 / pitch_lag_scale + 0.5)),
        minlag = math.max(2, math.floor(8 / pitch_lag_scale + 0.5)),
        decim = 2,
        window = 640,
      })
      if f0 and pitch_offset ~= 0 then f0 = f0 * 2 ^ (pitch_offset / 12) end
      local midi = f0 and util.hz_to_midi(f0) or nil
      local monophonic = clarity ~= nil and clarity >= 0.56
      local low_ratio = dsp.low_ratio(f, o.time)
      notes[#notes + 1] = {
        time = o.time,
        beat = o.time / beat_len,
        strength = o.strength,
        f0 = f0,
        midi = midi,
        midi_round = midi and util.round(midi) or nil,
        clarity = clarity or 0,
        rms = rms or 0,
        low_ratio = low_ratio,
        monophonic = monophonic,
      }
      pitch_count = pitch_count + 1
    end
    if progress and (pitch_count % 20 == 0) then
      progress(0.55 + 0.4 * math.min(1, i / math.max(1, #onsets)))
    end
  end

  local key_pitches = {}
  for _, note in ipairs(notes) do
    if note.midi and note.clarity >= 0.55 and note.midi >= 30 and note.midi <= 88 then
      key_pitches[#key_pitches + 1] = {
        midi = note.midi,
        weight = (note.strength or 0.5) * note.clarity,
      }
    end
  end
  local key_root, key_mode, key_conf = dsp.detect_key(key_pitches)
  if #key_pitches < 3 then
    key_conf = 0
  end
  local chord_sequence = chords.detect(notes, duration, beat_len, bar_beats)

  if progress then progress(0.97) end
  local elapsed = os.clock() - t_start
  return {
    rate = rate,
    duration = duration,
    samples_count = n,
    features = f,
    odf = odf,
    onsets = onsets,
    bpm = bpm,
    bpm_detected = tempo.detected,
    bpm_project = tempo.project,
    bpm_source = tempo.source,
    bpm_confidence = tempo.confidence,
    tempo = tempo,
    phase = tempo.phase,
    beat_len = beat_len,
    bar_beats = bar_beats,
    grid = 0.25,
    activity = activity,
    notes = notes,
    pitch_count = pitch_count,
    key_root = key_root,
    key_mode = key_mode,
    key_confidence = key_conf,
    chords = chord_sequence,
    analyze_seconds = elapsed,
  }
end

function M.summary(a, i18n, lang)
  local key_name = util.pitch_class_name(a.key_root) .. ' ' .. i18n.t(lang, a.key_mode == 'major' and 'detected_key_major' or 'detected_key_minor')
  return i18n.t(lang, 'analysis_result', a.bpm, #a.onsets, util.pitch_class_name(a.key_root), i18n.t(lang, a.key_mode == 'major' and 'detected_key_major' or 'detected_key_minor'), math.floor((a.bpm_confidence or 0) * 100))
end

return M
