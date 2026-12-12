-- @description ReaMIDIValhalla
-- @author p7x
-- @version 1.0
-- @changelog
--   - Added optional live MIDI editing. ReaMidiValhalla discovers its generated parts using source and batch metadata, with a track and take name fallback for older projects. Updates are undoable.
--   - Added four-way groove variation switching on existing MIDI tracks.
--   - Expanded the catalog to 33 genre presets across Metal, Rock, Pop, Electronic, Hip-hop, and Jazz, including Nu Metal, Djent, Metalcore, Power, Groove, Symphonic, Industrial, and Sludge.
--   - Added a shell installer that downloads the latest GitHub Release ZIP and installs it into REAPER's scripts folder.
--   - Added GitHub Actions checks for `main` and pull requests, plus release publishing of the ZIP, SHA-256 checksums, and walkthrough video on `v*` tags.
--   - Added Russian and English documentation, interface and MIDI screenshots, and a walkthrough video.
--   - Added tests for existing MIDI discovery and translations for all genre presets.
-- @provides
--   [main] ReaMidiValhalla/Install > ReaMidiValhalla/Install.lua
--   [main] ReaMidiValhalla/lib/notemap.lua > ReaMidiValhalla/notemap.lua
--   ReaMidiValhalla/Install > ReaMidiValhalla/New file 3.lua
--   [main] ReaMidiValhalla/lib/analyze.lua > ReaMidiValhalla/analyze.lua
--   ReaMidiValhalla/lib/bass.lua > ReaMidiValhalla/bass.lua
--   [main] ReaMidiValhalla/lib/chords.lua
--   [main] ReaMidiValhalla/lib/dsp.lua
--   [main] ReaMidiValhalla/lib/engine.lua
--   [main] ReaMidiValhalla/lib/grove_presets.lua
--   [main] ReaMidiValhalla/lib/i18n.lua
--   [main] ReaMidiValhalla/lib/keys.lua
--   [main] ReaMidiValhalla/lib/patterns.lua
--   [main] ReaMidiValhalla/lib/settings.lua
--   [main] ReaMidiValhalla/lib/util.lua
--   [main] ReaMidiValhalla/lib/wav.lua
--   [main] ReaMidiValhalla/reference/imhui_defs.lua
--   [main] ReaMidiValhalla/reference/reaimgui_doc.html
--   [main] ReaMidiValhalla/tests/analyze_file.lua
--   [main] ReaMidiValhalla/tests/run.lua
-- @screenshot
--   https://github.com/p7x-dev/reamidivalhalla/blob/main/screenshots/about.png
--   https://github.com/p7x-dev/reamidivalhalla/blob/main/screenshots/drum-settings.png
-- @about
--   # ReaMidiValhalla
--
--   [Русский README](README.md)
--
--   A REAPER script that analyzes a selected guitar audio item and creates drum, bass, and keyboard MIDI tracks. The source audio item is left untouched.
--
--   ## Features
--
--   - Detects tempo, onsets, key, and a per-bar chord sequence.
--   - Offers automatic, project, detected, and manual tempo modes, plus first-beat phase adjustment.
--   - Analyzes the full item or the active REAPER time selection.
--   - Generates separate drum, bass, and keyboard MIDI tracks.
--   - Cycles through four structurally different groove variations, including on sparse riffs.
--   - Plays the generated tracks through the REAPER transport for auditioning.
--   - Provides Metal, Rock, Pop, Electronic, Hip-hop, and Jazz drum styles.
--   - Includes built-in Metal and Rock subgenre presets.
--   - Supports 4/4 and 3/4 meter for analysis and generated parts.
--   - Includes density, complexity, accent, swing, and humanize controls for drums, bass, and keyboard parts.
--   - Saves and loads named user presets.
--   - Supports custom drum note maps and Russian/English UI text.
--
--   ## Install
--
--   For a terminal install, download `install.sh` and run `bash install.sh`. It downloads the current files from GitHub and puts them in REAPER's scripts folder. Load `ReaMidiValhalla/Install_ReaMidiValhalla.lua` once through **Actions → Show action list → ReaScript → Load** to register the action.
--
--   1. In REAPER, open **Actions → Show action list → ReaScript → Load** and select `Install_ReaMidiValhalla.lua`.
--   2. The installer copies the script and `lib/` into `Scripts/ReaMidiValhalla` and registers the **ReaMidiValhalla** action.
--   3. Select one guitar audio item and run the action from the Actions list.
--   4. Choose drum style and instruments, then click **Generate**.
--
--   ReaImGui is required. The installer checks for it and displays a hint if it is missing; install ReaImGui through ReaPack.
--
--   The installer unregisters the old **Riff Analyzer** action if present. Previously saved **Riff Analyzer** settings are loaded automatically.
--
--   For a manual install, copy `ReaMidiValhalla.lua` and `lib/` into the REAPER scripts directory and load the script from Actions.
--
--   The script creates new MIDI tracks. Assign instruments to those tracks, or select target FX before generating.
--
--   ## Drum styles
--
--   | Style | Groove character |
--   | --- | --- |
--   | Metal | Dense hats, double kick, accents, and fills. |
--   | Rock | Straight rock groove with less frequent hats. |
--   | Pop | Clear downbeat kick and steady backbeat. |
--   | Electronic | Four-on-the-floor kick, sequenced hats, and a dense grid. |
--   | Hip-hop | Half-time snare, syncopated kick, and hats. |
--   | Jazz | Ride pattern, lighter kick, and varied snare comping. |
--
--   The genre menu includes 33 presets: Metal (Heavy, Thrash, Death, Doom, Black, Progressive, Nu Metal, Djent, Metalcore, Power, Groove, Symphonic, Industrial, Sludge), Rock (Hard Rock, Punk, Alternative, Blues Rock), Pop (Radio, Dance, Indie, Ballad), Electronic (House, Techno, Breakbeat, Ambient), Hip-hop (Boom bap, Trap, Lo-fi), and Jazz (Swing, Bebop, Fusion, Shuffle). Each preset sets the style and core groove controls while preserving your note map and humanize values. You can continue adjusting the controls manually.
--
--   After generation, the **Previous** and **Next** buttons cycle through four variations on the existing MIDI tracks, with the current variation number shown nearby. **Generate new MIDI set** runs a new analysis and creates a separate set of tracks.
--
--   The **Live MIDI editing** checkbox controls whether part controls and presets update matching ReaMidiValhalla MIDI parts. Select the source audio or one of its MIDI items to let the script find the output. It is off by default, so you can adjust settings without changing the generated parts. Variation switching updates MIDI regardless of this checkbox. Genre presets cover metal, rock, pop, electronic, hip-hop, and jazz.
--
--   See the [live editing guide](docs/LIVE_EDITING.md), [genre preset catalog](docs/GENRE_PRESETS.md), and [implementation notes](docs/IMPLEMENTATION.md) for details.
--
--   The 3/4 meter applies to drums, bass, keyboard parts, and chord grouping.
--
--   Each style has four variations. They change the kick, snare, and cymbal pattern; repeated generation also remains distinct on sparse source material. Humanize applies to drums, bass, and keyboard parts, with separate timing and velocity ranges for drum articulations.



local info = debug.getinfo(1, 'S')
local script_path = info.source:match('^@(.*)$') or 'ReaMidiValhalla.lua'
local dir = script_path:match('^(.*)[/\\]') or '.'
package.path = dir .. '/?.lua;' .. package.path

if not reaper.ImGui_CreateContext then
  reaper.MB('ReaImGui is required. Install reaper_imgui-x86_64.so into UserPlugins.', 'ReaMidiValhalla', 0)
  return
end

local util = require('lib.util')
local i18n = require('lib.i18n')
local settings = require('lib.settings')
local notemap = require('lib.notemap')
local analyze = require('lib.analyze')
local engine = require('lib.engine')
local groove_presets = require('lib.groove_presets')

local S = settings.load()
local state = {
  analysis = nil,
  job = nil,
  error = nil,
  status = nil,
  fx_open = false,
  fx_request = false,
  fx_was_visible = false,
  fx_mode = 'generate',
  fx_list = nil,
  fx_search = '',
  fx_show_effects = false,
  fx_selected_full = S.target_fx ~= '' and S.target_fx or nil,
  fx_selected_display = S.target_fx_display ~= '' and S.target_fx_display or nil,
  last_drums_track = nil,
  last_bass_track = nil,
  last_created = nil,
  last_source = nil,
  last_generation_settings = nil,
  last_variation_base_seed = nil,
  last_variation_index = 0,
  last_source_position = nil,
  auditioning_output = false,
  live_editing = false,
  live_update_pending = S.live_update and true or false,
  preset_name = '',
  selected_preset = nil,
}
local ui_test = os.getenv('RA_UI_TEST') == '1'
local ui_frames = 0
local ui_started = false
local ui_finished = false
local context_destroyed = false

local ctx = reaper.ImGui_CreateContext('ReaMidiValhalla', 0)
local font = nil
local font_file = '/usr/share/fonts/TTF/DejaVuSans.ttf'
if util.file_exists(font_file) then
  local ok, f = pcall(reaper.ImGui_CreateFontFromFile, font_file, 0, 0)
  if ok then font = f end
end
if not font then
  local ok, f = pcall(reaper.ImGui_CreateFont, 'sans-serif', 0)
  if ok then font = f end
end
if font then reaper.ImGui_Attach(ctx, font) end

local POPUP_ID = '###rmv_fx_picker'

local function tr(key, ...)
  return i18n.t(S.lang, key, ...)
end

local function save()
  settings.save(S)
  if state.live_editing and S.live_update then state.live_update_pending = true end
end

local function cleanup()
  if context_destroyed then return end
  context_destroyed = true
  state.job = nil
  local ok, err = pcall(save)
  if not ok and reaper.ShowConsoleMsg then
    reaper.ShowConsoleMsg('[ReaMidiValhalla] settings save failed while closing: ' .. tostring(err) .. '\n')
  end
  if ctx and reaper.ImGui_DestroyContext then
    local destroy_ok, destroy_err = pcall(reaper.ImGui_DestroyContext, ctx)
    if not destroy_ok and reaper.ShowConsoleMsg then
      reaper.ShowConsoleMsg('[ReaMidiValhalla] ImGui cleanup failed: ' .. tostring(destroy_err) .. '\n')
    end
    ctx = nil
  end
end

local function flag(name, default)
  local fn = reaper['ImGui_' .. name]
  if type(fn) == 'function' then
    local ok, v = pcall(fn)
    if ok then return v end
  elseif type(fn) == 'number' then
    return fn
  end
  return default or 0
end

local function set_error(e)
  state.error = e
  state.status = nil
end

local function error_text(e)
  if type(e) ~= 'string' then return tostring(e) end
  local key = e:match('^([%a_][%w_]*)')
  if key and i18n.has(S.lang, key) then
    local tail = e:sub(#key + 1)
    return tr(key) .. tail
  end
  return e
end

local function combo(label, index, items, width)
  if width then reaper.ImGui_SetNextItemWidth(ctx, width) end
  local csv = table.concat(items, '\0') .. '\0'
  local changed, v = reaper.ImGui_Combo(ctx, label, index, csv)
  return changed, v
end

local function slider(label, value, mn, mx, width, tooltip)
  if width then reaper.ImGui_SetNextItemWidth(ctx, width) end
  local changed, v = reaper.ImGui_SliderInt(ctx, label, value, mn, mx, '%d')
  if tooltip and reaper.ImGui_SetItemTooltip then reaper.ImGui_SetItemTooltip(ctx, tooltip) end
  return changed, v
end

local function checkbox(label, value, tooltip)
  local changed, v = reaper.ImGui_Checkbox(ctx, label, value)
  if tooltip and reaper.ImGui_SetItemTooltip then reaper.ImGui_SetItemTooltip(ctx, tooltip) end
  return changed, v
end

local function index_of(t, value)
  for i, v in ipairs(t) do
    if v == value then return i - 1 end
  end
  return 0
end

local function map_ids(kind)
  return notemap.preset_ids(kind)
end

local function map_labels(kind)
  local out = {}
  for i, id in ipairs(notemap.preset_ids(kind)) do
    local p = notemap.get(id)
    out[i] = p.label .. (p.verified and '' or ' *')
  end
  return out
end

local start_job

local function open_fx(mode)
  state.fx_mode = mode
  state.fx_open = true
  state.fx_request = true
  if not state.fx_list then state.fx_list = engine.installed_fx() end
  if mode == 'drums' then
    state.fx_selected_full = S.target_fx_drums ~= '' and S.target_fx_drums or nil
    state.fx_selected_display = S.target_fx_drums_display ~= '' and S.target_fx_drums_display or nil
  else
    state.fx_selected_full = S.target_fx_bass ~= '' and S.target_fx_bass or nil
    state.fx_selected_display = S.target_fx_bass_display ~= '' and S.target_fx_bass_display or nil
  end
end

start_job = function(fx_drums, fx_bass, edit_existing, supplied_source, existing_outputs, output_metadata)
  if state.job then return end
  local src, serr = supplied_source, nil
  if not src then src, serr = engine.get_selected_source() end
  if not src then
    set_error(serr or 'err_no_item')
    return
  end
  state.live_update_pending = false
  local snap = util.copy(S)
  if snap.source.use_time_selection and not edit_existing then
    local cropped, crop_error = engine.source_for_time_selection(src)
    if not cropped then
      set_error(crop_error)
      return
    end
    src = cropped
  end
  local generation = 0
  local variation_base_seed
  if edit_existing then
    output_metadata = output_metadata or {}
    snap.variation_index = output_metadata.variation_index or 0
    snap.generation_id = output_metadata.batch ~= '' and output_metadata.batch
      or ('adopt-' .. tostring(src.position) .. '-' .. tostring(src.length))
    variation_base_seed = output_metadata.variation_base_seed or 0
    if variation_base_seed == 0 then
      local clock = reaper.time_precise and reaper.time_precise() or os.clock()
      variation_base_seed = math.floor((clock * 1000000 + os.time() * 997) % 2147483647)
    end
  else
    generation = tonumber(reaper.GetExtState('ReaMidiValhalla', 'generation_counter'))
      or tonumber(reaper.GetExtState('RiffAnalyzer', 'generation_counter')) or 0
    generation = generation + 1
    reaper.SetExtState('ReaMidiValhalla', 'generation_counter', tostring(generation), true)
    local clock = reaper.time_precise and reaper.time_precise() or os.clock()
    snap.variation_index = (generation - 1) % 4
    variation_base_seed = math.floor((clock * 1000000 + os.time() * 997 + generation * 104729) % 2147483647)
    snap.generation_id = tostring(generation) .. '-' .. tostring(math.floor(clock * 1000))
  end
  snap.variation_base_seed = variation_base_seed
  snap.variation_seed = (variation_base_seed + snap.variation_index * 104729) % 2147483647
  state.error = nil
  state.status = nil
  local samples, rerr, sample_rate = engine.read_take_audio(src, 11025)
  if not samples then
    set_error(rerr or 'err_no_audio')
    return
  end
  local project_bpm = engine.get_project_tempo()
  local phase = engine.get_project_phase(src.position)
  state.job = {
    progress = 0.5,
    stage = 'stage_features',
    fx_drums = fx_drums,
    fx_bass = fx_bass,
    snap = snap,
    variation_base_seed = variation_base_seed,
    source = src,
    edit_existing = edit_existing and true or false,
    existing_outputs = existing_outputs,
    co = coroutine.create(function()
      local a, aerr = analyze.analyze_samples(samples, sample_rate or 11025, {
        project_bpm = project_bpm,
        project_phase = phase,
        tempo_mode = snap.source.tempo_mode or 'auto',
        manual_bpm = snap.source.manual_bpm or 120,
        phase_offset = (snap.source.phase_offset or 0) / 100,
        bar_beats = snap.drums.meter == '3/4' and 3 or 4,
        sensitivity = snap.source.sensitivity,
        input = snap.source.input,
        pitch_offset = engine.pitch_offset(src),
        pitch_lag_scale = src.playrate or 1,
        max_pitch_notes = 500,
        progress = function(p)
          local stage = 'stage_pitch'
          if p < 0.5 then stage = 'stage_features'
          elseif p < 0.65 then stage = 'stage_tempo' end
          coroutine.yield(stage, 0.5 + p * 0.45)
        end,
      })
      if not a then error(aerr or 'err_unknown') end
      state.job.analysis = a
      coroutine.yield('stage_build', 0.97)
      if edit_existing and not S.live_update then
        state.job.result = { cancelled = true }
        coroutine.yield('stage_write', 1)
        return
      end
      local created, cerr
      if edit_existing then
        created, cerr = engine.update_outputs(a, snap, existing_outputs, src)
      else
        created, cerr = engine.create_outputs(a, snap, fx_drums, fx_bass, src)
      end
      if not created then error(cerr or 'err_write_midi') end
      state.job.result = { analysis = a, created = created, source = state.job.source, source_position = src.position }
      coroutine.yield('stage_write', 1)
    end),
  }
end

local function audition_map()
  local track = state.last_drums_track
  local valid = false
  if track then
    local ok, v = pcall(reaper.ValidatePtr2, 0, track, 'MediaTrack*')
    valid = ok and v and true or false
  end
  if not valid then
    set_error('err_no_drums_track')
    return
  end
  local pos = reaper.GetCursorPosition()
  local bpm = engine.get_project_tempo()
  local bar = 4 * 60 / math.max(1, bpm)
  reaper.Undo_BeginBlock2(0)
  reaper.PreventUIRefresh(1)
  local item = reaper.CreateNewMIDIItemInProj(track, pos, pos + bar, false)
  local take = item and reaper.GetActiveTake(item)
  if not item or not take then
    reaper.PreventUIRefresh(-1)
    reaper.Undo_EndBlock2(0, tr('undo_label'), -1)
    set_error('err_write_midi')
    return
  end
  reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', tr('item_audition'), true)
  local idx = 0
  for _, art in ipairs(notemap.drum_order) do
    local note = notemap.note(S.drums.map, art, S.user_maps)
    if note then
      local ppq = idx * 240
      reaper.MIDI_InsertNote(take, false, false, ppq, ppq + 120, 0, note, 100, false)
      idx = idx + 1
    end
  end
  reaper.MIDI_Sort(take)
  reaper.UpdateItemInProject(item)
  reaper.SelectAllMediaItems(0, false)
  reaper.SetMediaItemSelected(item, true)
  reaper.SetEditCurPos(pos, true, false)
  reaper.Main_OnCommand(1007, 0)
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock2(0, tr('undo_label') .. ' / audition', -1)
  reaper.UpdateArrange()
  state.status = tr('audition_created')
end

local function draw_source_tab(src, src_err)
  if src then
    reaper.ImGui_Text(ctx, tr('source_item') .. ': ' .. (src.name ~= '' and src.name or '—'))
    local rate = 0
    local okr, sr = pcall(reaper.GetMediaSourceSampleRate, src.source)
    if okr and sr then rate = sr end
    reaper.ImGui_Text(ctx, string.format('%s: %s · %s: %d Hz · %s: %d', tr('duration'), util.format_duration(src.length), tr('sample_rate'), math.floor(rate + 0.5), tr('source_track'), src.track_index + 1))
    reaper.ImGui_Text(ctx, string.format('%s: %.2f', tr('project_bpm'), engine.get_project_tempo()))
  elseif src_err == 'err_many_items' then
    reaper.ImGui_TextColored(ctx, 0xFFB040FF, tr('err_many_items'))
  else
    reaper.ImGui_TextDisabled(ctx, tr('select_item_hint'))
  end
  reaper.ImGui_Spacing(ctx)
  reaper.ImGui_Separator(ctx)

  local modes = { 'auto', 'di', 'processed' }
  local labels = { tr('input_auto'), tr('input_di'), tr('input_processed') }
  local ch, v = combo(tr('input_type'), index_of(modes, S.source.input), labels, 220)
  if ch then S.source.input = modes[v + 1]; save() end

  local csel, vsel = checkbox(tr('use_time_selection'), S.source.use_time_selection or false)
  if csel then S.source.use_time_selection = vsel; save() end
  reaper.ImGui_TextDisabled(ctx, tr('time_selection_hint'))

  local tempo_modes = { 'auto', 'project', 'detect', 'manual' }
  local tempo_labels = { tr('tempo_auto'), tr('tempo_project'), tr('tempo_detect'), tr('tempo_manual') }
  local ctm, vtm = combo(tr('tempo_mode'), index_of(tempo_modes, S.source.tempo_mode or 'auto'), tempo_labels, 250)
  if ctm then S.source.tempo_mode = tempo_modes[vtm + 1]; save() end
  if S.source.tempo_mode == 'manual' then
    local cbpm, vbpm = slider(tr('manual_bpm'), S.source.manual_bpm or 120, 50, 240, 180)
    if cbpm then S.source.manual_bpm = vbpm; save() end
  end
  local cphase, vphase = slider(tr('phase_offset') .. ' (%)', S.source.phase_offset or 0, -50, 50, 180, tr('phase_hint'))
  if cphase then S.source.phase_offset = vphase; save() end
  local ch3, v3 = slider(tr('sensitivity'), S.source.sensitivity, 0, 100, 180, tr('sensitivity'))
  if ch3 then S.source.sensitivity = v3; save() end

  local a = state.analysis
  if a then
    reaper.ImGui_Spacing(ctx)
    reaper.ImGui_Separator(ctx)
    reaper.ImGui_Text(ctx, tr('used_bpm') .. ': ' .. string.format('%.2f', a.bpm))
    reaper.ImGui_Text(ctx, tr('detected_bpm') .. ': ' .. string.format('%.2f', a.bpm_detected))
    if a.bpm_project then
      reaper.ImGui_Text(ctx, tr('project_bpm') .. ': ' .. string.format('%.2f', a.bpm_project))
    end
    reaper.ImGui_Text(ctx, tr('onsets') .. ': ' .. #a.onsets)
    reaper.ImGui_Text(ctx, tr('key') .. ': ' .. util.pitch_class_name(a.key_root) .. ' ' .. tr(a.key_mode == 'major' and 'detected_key_major' or 'detected_key_minor'))
    reaper.ImGui_Text(ctx, tr('confidence') .. ': ' .. math.floor((a.bpm_confidence or 0) * 100) .. '%')
    reaper.ImGui_Text(ctx, tr('key_confidence') .. ': ' .. math.floor((a.key_confidence or 0) * 100) .. '%')
    if (a.bpm_confidence or 0) < 0.35 then
      reaper.ImGui_TextColored(ctx, 0xFFB040FF, tr('low_tempo_confidence'))
    end
    if (a.key_confidence or 0) < 0.25 then
      reaper.ImGui_TextColored(ctx, 0xFFB040FF, tr('low_key_confidence'))
    end
    if a.chords then
      local symbols = {}
      for i, chord in ipairs(a.chords) do symbols[i] = chord and chord.symbol or tr('chord_unknown') end
      reaper.ImGui_TextWrapped(ctx, tr('chords') .. ': ' .. table.concat(symbols, '  ·  '))
    end
    reaper.ImGui_TextDisabled(ctx, string.format('%s: %.2f s', tr('info'), a.analyze_seconds or 0))
    if a.bpm_project and math.abs(a.bpm - a.bpm_project) > 0.5 then
      reaper.ImGui_TextWrapped(ctx, tr('tempo_project_mismatch', a.bpm_detected, a.bpm_project))
    end
  end
end

local function draw_drums_tab()
  local d = S.drums
  local ch, v = checkbox(tr('enable_drums'), d.enabled)
  if ch then d.enabled = v; save() end
  reaper.ImGui_BeginDisabled(ctx, not d.enabled)

  local preset_items = { { id = '', label = 'subgenre_custom' } }
  for _, preset in ipairs(groove_presets.list()) do preset_items[#preset_items + 1] = preset end
  local preset_ids, preset_labels = {}, {}
  for i, preset in ipairs(preset_items) do
    preset_ids[i] = preset.id
    preset_labels[i] = tr(preset.label)
  end
  local cp, vp = combo(tr('subgenre_preset'), index_of(preset_ids, d.subgenre_preset or ''), preset_labels, 300)
  if cp then
    local preset_id = preset_ids[vp + 1]
    if preset_id == '' then
      d.subgenre_preset = ''
    else
      groove_presets.apply(d, preset_id)
      state.status = tr('subgenre_applied')
    end
    save()
  end
  reaper.ImGui_TextDisabled(ctx, tr('subgenre_hint'))

  local meters = { '4/4', '3/4' }
  local meter_labels = { tr('meter_4_4'), tr('meter_3_4') }
  local cmet, vmet = combo(tr('time_signature'), index_of(meters, d.meter or '4/4'), meter_labels, 180)
  if cmet then d.meter = meters[vmet + 1]; save() end

  local styles = { 'metal', 'rock', 'pop', 'electronic', 'hiphop', 'jazz' }
  local slabs = {
    tr('style_metal'), tr('style_rock'), tr('style_pop'),
    tr('style_electronic'), tr('style_hiphop'), tr('style_jazz'),
  }
  local cs, vs = combo(tr('style'), index_of(styles, d.style), slabs, 220)
  if cs then d.style = styles[vs + 1]; save() end

  local cd, vd = slider(tr('density'), d.density, 0, 100, 180)
  if cd then d.density = vd; save() end
  local cc, vc = slider(tr('complexity'), d.complexity, 0, 100, 180)
  if cc then d.complexity = vc; save() end
  local ca, va = slider(tr('accents'), d.accents, 0, 100, 180)
  if ca then d.accents = va; save() end

  local ids = map_ids('drums')
  local cm, vm = combo(tr('note_map'), index_of(ids, d.map), map_labels('drums'), 280)
  if cm then d.map = ids[vm + 1]; save() end
  if not notemap.is_verified(d.map) then
    reaper.ImGui_TextDisabled(ctx, tr('unverified'))
  end

  reaper.ImGui_Spacing(ctx)
  reaper.ImGui_Separator(ctx)
  local cg, vg = checkbox(tr('ghost_notes'), d.ghost)
  if cg then d.ghost = vg; save() end
  local cf, vf = checkbox(tr('fills'), d.fills)
  if cf then d.fills = vf; save() end
  local cv, vv = checkbox(tr('test_variation'), d.test_variation, tr('test_variation_hint'))
  if cv then d.test_variation = vv; save() end
  local ck, vk = checkbox(tr('double_kick'), d.double_kick)
  if ck then d.double_kick = vk; save() end
  local cr, vr = checkbox(tr('crash_accent'), d.crash)
  if cr then d.crash = vr; save() end

  reaper.ImGui_Spacing(ctx)
  local sw, vsw = slider(tr('swing') .. ' (%)', d.swing, 0, 100, 180)
  if sw then d.swing = vsw; save() end
  local ht, vht = slider(tr('humanize_time') .. ' (ms)', d.humanize_time, 0, 30, 180)
  if ht then d.humanize_time = vht; save() end
  local hv, vhv = slider(tr('humanize_vel'), d.humanize_vel, 0, 40, 180)
  if hv then d.humanize_vel = vhv; save() end

  reaper.ImGui_EndDisabled(ctx)
end

local function draw_bass_tab()
  local b = S.bass
  local ch, v = checkbox(tr('enable_bass'), b.enabled)
  if ch then b.enabled = v; save() end
  reaper.ImGui_BeginDisabled(ctx, not b.enabled)

  local modes = { 'auto', 'track', 'root' }
  local mlabels = { tr('bass_mode_auto'), tr('bass_mode_track'), tr('bass_mode_root') }
  local cm, vm = combo(tr('bass_mode'), index_of(modes, b.mode), mlabels, 300)
  if cm then b.mode = modes[vm + 1]; save() end

  local co, vo = slider(tr('octave'), b.octave, 0, 2, 120)
  if co then b.octave = vo; save() end
  local cmin, vmin = slider(tr('range_min'), b.min_note, 0, 60, 120)
  if cmin then b.min_note = vmin; save() end
  reaper.ImGui_SameLine(ctx)
  reaper.ImGui_TextDisabled(ctx, util.note_name(b.min_note))
  local cmax, vmax = slider(tr('range_max'), b.max_note, 12, 84, 120)
  if cmax then b.max_note = vmax; save() end
  reaper.ImGui_SameLine(ctx)
  reaper.ImGui_TextDisabled(ctx, util.note_name(b.max_note))

  local km = { 'auto', 'override' }
  local kl = { tr('key_auto'), tr('key_override') }
  local ck, vk = combo(tr('key_mode'), index_of(km, b.key_mode), kl, 260)
  if ck then b.key_mode = km[vk + 1]; save() end
  if b.key_mode == 'override' then
    local roots = {}
    for i = 0, 11 do roots[i + 1] = util.pitch_class_name(i) end
    local cr, vr = combo(tr('key'), b.key_root, roots, 120)
    if cr then b.key_root = vr; save() end
    local scales = { 'minor', 'major' }
    local sl = { tr('scale_minor'), tr('scale_major') }
    local csc, vsc = combo(tr('scale'), index_of(scales, b.scale), sl, 150)
    if csc then b.scale = scales[vsc + 1]; save() end
    reaper.ImGui_TextDisabled(ctx, tr('key_override_applies'))
  end

  local cf, vf = slider(tr('follow_rhythm'), b.follow, 0, 100, 180)
  if cf then b.follow = vf; save() end
  local cq, vq = slider(tr('grid') .. ' %', b.quantize, 0, 100, 180)
  if cq then b.quantize = vq; save() end
  local ht, vht = slider(tr('humanize_time') .. ' (ms)', b.humanize_time, 0, 30, 180)
  if ht then b.humanize_time = vht; save() end
  local hv, vhv = slider(tr('humanize_vel'), b.humanize_vel, 0, 40, 180)
  if hv then b.humanize_vel = vhv; save() end

  reaper.ImGui_TextDisabled(ctx, tr('note_distorted'))
  reaper.ImGui_EndDisabled(ctx)
end

local function draw_keyboard_tab()
  local k = S.keys
  local ch, v = checkbox(tr('enable_keys'), k.enabled)
  if ch then k.enabled = v; save() end
  reaper.ImGui_BeginDisabled(ctx, not k.enabled)
  local co, vo = slider(tr('keys_octave'), k.octave, -2, 2, 160)
  if co then k.octave = vo; save() end
  local ht, vht = slider(tr('humanize_time') .. ' (ms)', k.humanize_time or 2, 0, 30, 180)
  if ht then k.humanize_time = vht; save() end
  local hv, vhv = slider(tr('humanize_vel'), k.humanize_vel or 4, 0, 40, 180)
  if hv then k.humanize_vel = vhv; save() end
  reaper.ImGui_TextDisabled(ctx, tr('keys_hint'))
  reaper.ImGui_EndDisabled(ctx)
end

local function draw_notes_tab()
  local ids = map_ids('drums')
  local cm, vm = combo(tr('preset'), index_of(ids, S.drums.map), map_labels('drums'), 280)
  if cm then S.drums.map = ids[vm + 1]; save() end
  local preset = S.drums.map
  if not notemap.is_verified(preset) then
    reaper.ImGui_TextWrapped(ctx, tr('map_unverified_note'))
  end
  reaper.ImGui_Separator(ctx)
  for _, art in ipairs(notemap.drum_order) do
    local note = notemap.note(preset, art, S.user_maps) or 0
    reaper.ImGui_Text(ctx, tr(art))
    reaper.ImGui_SameLine(ctx)
    reaper.ImGui_SetNextItemWidth(ctx, 90)
    local changed, val = reaper.ImGui_DragInt(ctx, '##note_' .. art, note, 1, 0, 127, '%d')
    if changed then
      notemap.set_user_note(S.user_maps, preset, art, val)
      save()
      state.status = tr('map_changed')
    end
    reaper.ImGui_SameLine(ctx)
    reaper.ImGui_TextDisabled(ctx, util.note_name(val or note))
  end
  reaper.ImGui_Spacing(ctx)
  if reaper.ImGui_Button(ctx, tr('reset_preset') .. '##mapreset') then
    notemap.reset_user(S.user_maps, preset)
    save()
    state.status = tr('map_reset')
  end
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, tr('audition_map') .. '##audition') then
    audition_map()
  end
  reaper.ImGui_TextDisabled(ctx, tr('audition_hint'))
end

local function draw_about_tab()
  reaper.ImGui_TextWrapped(ctx, tr('about_text'))
  reaper.ImGui_Spacing(ctx)
  reaper.ImGui_Text(ctx, tr('about_deps'))
  reaper.ImGui_TextDisabled(ctx, tr('about_path') .. ': ' .. dir)
end

local function draw_presets_tab()
  local changed, value = reaper.ImGui_InputTextWithHint(ctx, '##preset_name', tr('preset_name_hint'), state.preset_name, 0)
  if changed then state.preset_name = value end
  reaper.ImGui_SameLine(ctx)
  local name = (state.preset_name or ''):gsub('^%s+', ''):gsub('%s+$', '')
  reaper.ImGui_BeginDisabled(ctx, name == '')
  if reaper.ImGui_Button(ctx, tr('save_preset') .. '##save_full_preset') then
    settings.save_preset(S, name)
    state.selected_preset = name
    save()
    state.status = tr('preset_saved')
  end
  reaper.ImGui_EndDisabled(ctx)

  local names = {}
  for preset_name in pairs(S.presets or {}) do names[#names + 1] = preset_name end
  table.sort(names)
  if #names == 0 then
    reaper.ImGui_TextDisabled(ctx, tr('no_saved_presets'))
    return
  end
  local csel, vsel = combo(tr('saved_presets'), index_of(names, state.selected_preset), names, 280)
  if csel then state.selected_preset = names[vsel + 1] end
  reaper.ImGui_BeginDisabled(ctx, not state.selected_preset or not S.presets[state.selected_preset])
  if reaper.ImGui_Button(ctx, tr('load_preset') .. '##load_full_preset') then
    settings.load_preset(S, state.selected_preset)
    state.fx_selected_full = S.target_fx_drums ~= '' and S.target_fx_drums or nil
    state.fx_selected_display = S.target_fx_drums_display ~= '' and S.target_fx_drums_display or nil
    save()
    if S.live_update then state.live_update_pending = true end
    state.status = tr('preset_loaded')
  end
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, tr('delete_preset') .. '##delete_full_preset') then
    settings.delete_preset(S, state.selected_preset)
    state.selected_preset = nil
    save()
    state.status = tr('preset_deleted')
  end
  reaper.ImGui_EndDisabled(ctx)
end

local function draw_fx_popup()
  if state.fx_open and state.fx_request then
    reaper.ImGui_OpenPopup(ctx, POPUP_ID, 0)
    state.fx_request = false
  end
  if state.fx_open then
    reaper.ImGui_SetNextWindowSize(ctx, 580, 500, flag('Cond_Appearing', 0))
    local visible = reaper.ImGui_BeginPopupModal(ctx, POPUP_ID, nil, 0)
    if visible then
      state.fx_was_visible = true
      reaper.ImGui_TextWrapped(ctx, tr('fx_picker_hint'))
      local ch, txt = reaper.ImGui_InputTextWithHint(ctx, '##fx_search', tr('fx_search'), state.fx_search, 0)
      if ch then state.fx_search = txt end
      local ce, ve = reaper.ImGui_Checkbox(ctx, tr('show_effects'), state.fx_show_effects)
      if ce then state.fx_show_effects = ve end
      if not state.fx_list then state.fx_list = engine.installed_fx() end
      local list = state.fx_list or {}
      local filter = state.fx_search:lower()
      reaper.ImGui_BeginChild(ctx, '##fx_list', 0, 300, flag('ChildFlags_Borders', 0))
      local shown = 0
      for i, item in ipairs(list) do
        if (state.fx_show_effects or item.instrument) then
          local hay = (item.display .. ' ' .. item.full):lower()
          if filter == '' or hay:find(filter, 1, true) then
            local selected = state.fx_selected_full == item.full
            local label = (item.instrument and '[I] ' or '[F] ') .. item.display .. '##fx_' .. i
            if reaper.ImGui_Selectable(ctx, label, selected) then
              state.fx_selected_full = item.full
              state.fx_selected_display = item.display
            end
            shown = shown + 1
            if shown >= 600 then break end
          end
        end
      end
      if shown == 0 then
        reaper.ImGui_TextDisabled(ctx, tr('none'))
      end
      reaper.ImGui_EndChild(ctx)
      if state.fx_selected_display then
        reaper.ImGui_Text(ctx, tr('fx_selected') .. ': ' .. state.fx_selected_display)
      else
        reaper.ImGui_TextDisabled(ctx, tr('none_selected'))
      end
      reaper.ImGui_BeginDisabled(ctx, not state.fx_selected_full)
      if reaper.ImGui_Button(ctx, tr('fx_insert') .. '##fx_insert') then
        if state.fx_mode == 'drums' then
          S.target_fx_drums = state.fx_selected_full or ''
          S.target_fx_drums_display = state.fx_selected_display or ''
        else
          S.target_fx_bass = state.fx_selected_full or ''
          S.target_fx_bass_display = state.fx_selected_display or ''
        end
        save()
        state.fx_open = false
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_EndDisabled(ctx)
      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, tr('fx_skip') .. '##fx_skip') then
        if state.fx_mode == 'drums' then
          S.target_fx_drums = ''
          S.target_fx_drums_display = ''
        else
          S.target_fx_bass = ''
          S.target_fx_bass_display = ''
        end
        save()
        state.fx_open = false
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, tr('cancel') .. '##fx_cancel') then
        state.fx_open = false
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_EndPopup(ctx)
    elseif state.fx_was_visible then
      state.fx_open = false
      state.fx_was_visible = false
    end
  end
end

local function step_job()
  if not state.job then return end
  local co = state.job.co
  local ok, stage, frac = coroutine.resume(co)
  if not ok then
    set_error(tostring(stage))
    state.job = nil
    return
  end
  if coroutine.status(co) == 'dead' then
    local result = state.job.result
    if result and not result.cancelled then
      local job = state.job
      state.analysis = result.analysis
      state.last_drums_track = result.created.drums
      state.last_bass_track = result.created.bass
      state.last_created = result.created
      state.last_source = result.source
      state.last_generation_settings = util.copy(state.job.snap)
      state.last_variation_base_seed = state.job.variation_base_seed
      state.last_variation_index = state.job.snap.variation_index or 0
      state.last_source_position = result.source_position
      state.auditioning_output = false
      state.status = job.edit_existing and tr('live_updated')
        or string.format(tr('status_generated'), result.created.drums_notes or 0, result.created.bass_notes or 0, result.created.keys_notes or 0)
      local snap = job.snap
      local missing = false
      if snap and snap.drums.enabled and job.fx_drums and not result.created.fx_drums then missing = true end
      if snap and snap.bass.enabled and job.fx_bass and not result.created.fx_bass then missing = true end
      if missing then state.error = tr('status_fx_missing') end
    end
    state.job = nil
  else
    if stage then state.job.stage = stage end
    if frac then state.job.progress = frac end
  end
end

local function step_variation(delta)
  if state.job or not state.analysis or not state.last_created or not state.last_source then return end
  local variation = (state.last_variation_index + delta) % 4
  local snap = util.copy(state.last_generation_settings)
  snap.variation_index = variation
  snap.variation_seed = (state.last_variation_base_seed + variation * 104729) % 2147483647
  local updated, err = engine.update_outputs(state.analysis, snap, state.last_created, state.last_source)
  if not updated then
    set_error(err or 'err_variation_unavailable')
    return
  end
  state.last_generation_settings = snap
  state.last_variation_index = variation
  state.last_drums_track = updated.drums
  state.last_bass_track = updated.bass
  state.status = tr('variation_status', variation + 1)
end

local function process_live_update()
  if not state.live_update_pending or not S.live_update or state.job then return end
  state.live_update_pending = false
  local src, source_error = engine.get_selected_source()
  if not src and source_error == 'err_midi' and engine.get_source_for_selected_output then
    src = engine.get_source_for_selected_output()
  end
  if not src and source_error == 'err_no_item' and state.last_source and state.last_source.item then
    local valid = true
    if reaper.ValidatePtr2 then
      local ok, value = pcall(reaper.ValidatePtr2, 0, state.last_source.item, 'MediaItem*')
      valid = ok and value and true or false
    end
    if valid then src = state.last_source end
  end
  if not src then
    state.status = tr('live_select_source')
    return
  end
  local outputs, metadata = engine.find_outputs_for_source(src)
  if not outputs then
    state.status = tr('live_no_output')
    state.last_created = nil
    state.analysis = nil
    state.last_source = nil
    state.last_drums_track = nil
    state.last_bass_track = nil
    state.last_source_position = nil
    return
  end
  if metadata and metadata.source_position and metadata.source_length then
    src = util.copy(src)
    src.position = metadata.source_position
    src.length = metadata.source_length
  elseif S.source.use_time_selection then
    local cropped, crop_error = engine.source_for_time_selection(src)
    if not cropped then set_error(crop_error); return end
    src = cropped
  end
  local same_source = state.analysis and state.last_source
    and state.last_source.item == src.item
    and math.abs((state.last_source.position or 0) - src.position) < 0.001
    and math.abs((state.last_source.length or 0) - src.length) < 0.001
  if not same_source then
    start_job(nil, nil, true, src, outputs, metadata)
    return
  end
  state.last_created = outputs
  metadata = metadata or {}
  local variation_index = state.last_variation_index or metadata.variation_index or 0
  local variation_base_seed = state.last_variation_base_seed or metadata.variation_base_seed or 0
  if variation_base_seed == 0 then variation_base_seed = metadata.variation_base_seed or 0 end
  if variation_base_seed == 0 then
    local clock = reaper.time_precise and reaper.time_precise() or os.clock()
    variation_base_seed = math.floor((clock * 1000000 + os.time() * 997) % 2147483647)
  end
  local snap = util.copy(S)
  snap.variation_index = variation_index
  snap.variation_base_seed = variation_base_seed
  snap.generation_id = metadata.batch ~= '' and metadata.batch or ('adopt-' .. tostring(src.position) .. '-' .. tostring(src.length))
  snap.variation_seed = (variation_base_seed + variation_index * 104729) % 2147483647
  local updated, err = engine.update_outputs(state.analysis, snap, outputs, src)
  if not updated then set_error(err or 'err_variation_unavailable'); return end
  state.last_generation_settings = snap
  state.last_variation_index = variation_index
  state.last_variation_base_seed = variation_base_seed
  state.last_drums_track = updated.drums
  state.last_bass_track = updated.bass
  state.status = tr('live_updated')
end

local function ui_test_log(lines)
  local f = io.open('/tmp/rmv_ui_test.txt', 'w')
  if f then
    f:write(table.concat(lines, '\n'))
    f:close()
  end
end

local function draw()
  reaper.ImGui_SetNextWindowSize(ctx, 720, 860, flag('Cond_FirstUseEver', 0))
  local visible, open = reaper.ImGui_Begin(ctx, tr('title'), true, flag('WindowFlags_NoCollapse', 0))
  if not visible then
    reaper.ImGui_End(ctx)
    return open
  end
  if font then reaper.ImGui_PushFont(ctx, font, 15) end
  local src, src_err = engine.get_selected_source()
  local langs = { 'ru', 'en' }
  local lang_labels = { tr('russian'), tr('english') }
  local cl, vl = combo(tr('language') .. '##lang', index_of(langs, S.lang), lang_labels, 150)
  if cl then S.lang = langs[vl + 1]; save() end
  reaper.ImGui_SameLine(ctx)
  reaper.ImGui_TextDisabled(ctx, tr('about_deps'))
  reaper.ImGui_Separator(ctx)
  if reaper.ImGui_BeginTabBar(ctx, '##tabs', 0) then
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_source')) then
      state.live_editing = true
      draw_source_tab(src, src_err)
      state.live_editing = false
      reaper.ImGui_EndTabItem(ctx)
    end
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_drums')) then
      state.live_editing = true
      draw_drums_tab()
      state.live_editing = false
      reaper.ImGui_EndTabItem(ctx)
    end
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_bass')) then
      state.live_editing = true
      draw_bass_tab()
      state.live_editing = false
      reaper.ImGui_EndTabItem(ctx)
    end
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_keys')) then
      state.live_editing = true
      draw_keyboard_tab()
      state.live_editing = false
      reaper.ImGui_EndTabItem(ctx)
    end
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_notes')) then
      state.live_editing = true
      draw_notes_tab()
      state.live_editing = false
      reaper.ImGui_EndTabItem(ctx)
    end
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_presets')) then
      draw_presets_tab()
      reaper.ImGui_EndTabItem(ctx)
    end
    if reaper.ImGui_BeginTabItem(ctx, tr('tab_about')) then
      draw_about_tab()
      reaper.ImGui_EndTabItem(ctx)
    end
    reaper.ImGui_EndTabBar(ctx)
  end
  reaper.ImGui_Separator(ctx)
  if state.job then
    local p = state.job.progress or 0
    local text = tr(state.job.stage or 'analyzing') .. ' ' .. math.floor(p * 100) .. '%'
    reaper.ImGui_ProgressBar(ctx, p, -1, 0, text)
  elseif state.error then
    reaper.ImGui_TextColored(ctx, 0xFF5555FF, error_text(state.error))
  elseif state.status then
    reaper.ImGui_TextColored(ctx, 0x66CC88FF, state.status)
  else
    reaper.ImGui_TextDisabled(ctx, tr('status_ready'))
  end
  local function fx_display(full, display)
    if display and display ~= '' then return display end
    return tr('none_selected')
  end
  reaper.ImGui_Text(ctx, tr('target_fx_drums') .. ': ' .. fx_display(S.target_fx_drums, S.target_fx_drums_display))
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, tr('choose_fx') .. '##fx_drums') then
    open_fx('drums')
  end
  reaper.ImGui_Text(ctx, tr('target_fx_bass') .. ': ' .. fx_display(S.target_fx_bass, S.target_fx_bass_display))
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, tr('choose_fx') .. '##fx_bass') then
    open_fx('bass')
  end
  reaper.ImGui_TextDisabled(ctx, tr('fx_track_hint'))
  reaper.ImGui_BeginDisabled(ctx, state.job ~= nil)
  local generate_label = state.analysis and tr('generate_new_set') or tr('generate')
  if reaper.ImGui_Button(ctx, generate_label .. '##generate', 200, 0) then
    if not src then
      set_error(src_err or 'err_no_item')
    else
      local fd, fb = nil, nil
      if S.drums.enabled and S.target_fx_drums ~= '' then
        fd = { full = S.target_fx_drums, display = S.target_fx_drums_display }
      end
      if S.bass.enabled and S.target_fx_bass ~= '' then
        fb = { full = S.target_fx_bass, display = S.target_fx_bass_display }
      end
      start_job(fd, fb)
    end
  end
  reaper.ImGui_EndDisabled(ctx)
  local live_changed, live_value = checkbox(tr('live_update'), S.live_update or false, tr('live_update_hint'))
  if live_changed then
    S.live_update = live_value
    save()
    state.live_update_pending = live_value
  end
  if state.analysis then
    reaper.ImGui_Text(ctx, tr('variation_status', (state.last_variation_index or 0) + 1))
    reaper.ImGui_BeginDisabled(ctx, state.job ~= nil)
    if reaper.ImGui_Button(ctx, tr('variation_prev') .. '##variation_prev', 150, 0) then step_variation(-1) end
    reaper.ImGui_SameLine(ctx)
    if reaper.ImGui_Button(ctx, tr('variation_next') .. '##variation_next', 150, 0) then step_variation(1) end
    reaper.ImGui_EndDisabled(ctx)
  end
  if state.last_source_position then
    reaper.ImGui_SameLine(ctx)
    if reaper.ImGui_Button(ctx, tr(state.auditioning_output and 'stop_preview' or 'preview_output') .. '##preview_output', 200, 0) then
      if state.auditioning_output then
        reaper.Main_OnCommand(1016, 0)
        state.auditioning_output = false
      else
        reaper.SetEditCurPos(state.last_source_position, true, false)
        reaper.Main_OnCommand(1007, 0)
        state.auditioning_output = true
      end
    end
  end
  draw_fx_popup()
  if font then reaper.ImGui_PopFont(ctx) end
  reaper.ImGui_End(ctx)
  return open
end

local function loop()
  if context_destroyed then return end
  local open = draw()
  if not open then
    cleanup()
    return
  end
  step_job()
  process_live_update()
  if ui_test then
    ui_frames = ui_frames + 1
    if ui_frames == 12 and not ui_started then
      engine.select_first_audio_item()
      ui_started = true
      start_job(nil, nil)
    end
    if ui_started and not ui_finished and not state.job then
      ui_finished = true
      local lines = {}
      if state.analysis then
        local a = state.analysis
        lines[#lines + 1] = 'RESULT: OK'
        lines[#lines + 1] = string.format('bpm %.2f source %s onsets %d key %s %s', a.bpm, a.bpm_source, #a.onsets, util.pitch_class_name(a.key_root), a.key_mode)
        if state.last_drums_track then lines[#lines + 1] = 'drums track created' end
        if state.last_bass_track then lines[#lines + 1] = 'bass track created' end
        lines[#lines + 1] = 'status: ' .. tostring(state.status)
        lines[#lines + 1] = 'error: ' .. tostring(state.error)
      else
        lines[#lines + 1] = 'RESULT: FAIL'
        lines[#lines + 1] = tostring(state.error)
      end
      ui_test_log(lines)
      if os.getenv('RA_TEST_AUTOSAVE') == '1' then
        pcall(reaper.Main_SaveProject, 0, false)
      end
      pcall(reaper.Main_OnCommand, 40004, 0)
      return
    end
  end
  reaper.defer(loop)
end

if ui_test then
  ui_test_log({ 'START' })
end

reaper.defer(loop)
if reaper.atexit then reaper.atexit(cleanup) end
