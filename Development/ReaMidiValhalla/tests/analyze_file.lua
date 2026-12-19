-- @noindex

local wav = require('lib.wav')
local analyze = require('lib.analyze')
local patterns = require('lib.patterns')
local bass = require('lib.bass')
local settings = require('lib.settings')
local util = require('lib.util')

local src = arg[1]
if not src then
  print('usage: lua tests/analyze_file.lua <audio> [project_bpm] [tempo_mode]')
  os.exit(1)
end
local project_bpm = tonumber(arg[2])
local tempo_mode = arg[3] or (project_bpm and 'auto' or 'detect')
local tmp = '/tmp/rmv_analyze_input.wav'
local cmd = string.format('ffmpeg -y -v error -i %q -ac 1 -ar 11025 -c:a pcm_s16le %q', src, tmp)
local ok = os.execute(cmd)
if ok ~= 0 and ok ~= true then
  print('ffmpeg failed')
  os.exit(1)
end
local t0 = os.clock()
local data, err = wav.read(tmp)
if not data then print('read error: ' .. tostring(err)); os.exit(1) end
print(string.format('source: %s', src))
print(string.format('decoded: %.2fs @ %d Hz, %d samples', data.duration, data.rate, #data.samples))
local t1 = os.clock()
local a, aerr = analyze.analyze_samples(data.samples, data.rate, {
  project_bpm = project_bpm,
  project_phase = 0,
  tempo_mode = tempo_mode,
  sensitivity = 55,
  input = 'auto',
})
if not a then print('analysis error: ' .. tostring(aerr)); os.exit(1) end
local t2 = os.clock()
print(string.format('bpm: used %.2f (%s), detected %.2f (conf %.2f), project %s', a.bpm, a.bpm_source, a.bpm_detected, a.bpm_confidence, tostring(a.bpm_project)))
print(string.format('alignment: detected %.2f, project %.2f, phase %.3f, fit det %.3f proj %.3f', a.tempo.align_detected, a.tempo.align_project, a.phase, a.tempo.fit_detected, a.tempo.fit_project))
print(string.format('onsets: %d, notes: %d, key: %s %s (conf %.2f)', #a.onsets, #a.notes, util.pitch_class_name(a.key_root), a.key_mode, a.key_confidence))
print(string.format('activity cells: %d/%d active, max %.1f dB, threshold %.1f dB', a.activity.active_count, a.activity.count, a.activity.max_db, a.activity.threshold_db))
print(string.format('time: decode %.2fs, analysis %.2fs', t1 - t0, t2 - t1))
local s = settings.defaults()
s.user_maps = {}
local drums = patterns.generate(a, s.drums)
local bass_ev = bass.generate(a, s.bass)
print(string.format('drums: %d events, bass: %d events', #drums, #bass_ev))
local kick, snare, hat = 0, 0, 0
for _, e in ipairs(drums) do
  if e.art == 'kick' then kick = kick + 1
  elseif e.art == 'snare' or e.art == 'ghost_snare' then snare = snare + 1
  else hat = hat + 1 end
end
print(string.format('drums breakdown: kick %d, snare %d, other %d', kick, snare, hat))
local pmin, pmax = 127, 0
for _, e in ipairs(bass_ev) do
  if e.pitch < pmin then pmin = e.pitch end
  if e.pitch > pmax then pmax = e.pitch end
end
print(string.format('bass range: %s..%s', util.note_name(pmin), util.note_name(pmax)))
local lines = {}
for i = 1, math.min(20, #a.notes) do
  local n = a.notes[i]
  lines[#lines + 1] = string.format('%.2fs beat %.2f midi %s clr %.2f low %.2f str %.2f',
    n.time, n.beat, n.midi and string.format('%.1f', n.midi) or 'nil', n.clarity, n.low_ratio, n.strength)
end
print('first notes:')
print(table.concat(lines, '\n'))
os.remove(tmp)
