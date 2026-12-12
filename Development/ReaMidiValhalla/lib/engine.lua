-- @noindex

local util = require('lib.util')
local analyze = require('lib.analyze')
local patterns = require('lib.patterns')
local bass = require('lib.bass')
local keys = require('lib.keys')
local settings = require('lib.settings')
local i18n = require('lib.i18n')

local M = {}

local PPQ = 960

local function trim(s)
  return (s or ''):gsub('^%s+', ''):gsub('%s+$', '')
end

local function describe_audio_item(item)
  if not item then return nil, 'err_no_item' end
  local take = reaper.GetActiveTake(item)
  if not take then return nil, 'err_no_item' end
  if reaper.TakeIsMIDI(take) then return nil, 'err_midi' end
  local source = reaper.GetMediaItemTake_Source(take)
  if not source then return nil, 'err_not_audio' end
  local ch = reaper.GetMediaSourceNumChannels(source)
  if not ch or ch < 1 then return nil, 'err_not_audio' end
  local playrate = reaper.GetMediaItemTakeInfo_Value(take, 'D_PLAYRATE')
  local soffs = reaper.GetMediaItemTakeInfo_Value(take, 'D_STARTOFFS') or 0
  local preserve_pitch = reaper.GetMediaItemTakeInfo_Value(take, 'B_PPITCH') ~= 0
  local pitch = reaper.GetMediaItemTakeInfo_Value(take, 'D_PITCH') or 0
  if not playrate or playrate ~= playrate or playrate <= 0 then return nil, 'err_playrate' end
  if playrate < 0.1 or playrate > 10 then return nil, 'err_playrate_range' end
  if soffs ~= soffs then soffs = 0 end
  local pos = reaper.GetMediaItemInfo_Value(item, 'D_POSITION')
  local len = reaper.GetMediaItemInfo_Value(item, 'D_LENGTH')
  if not pos or not len or len <= 0 then return nil, 'err_no_item' end
  local track = reaper.GetMediaItem_Track(item)
  local track_index = math.floor(reaper.GetMediaTrackInfo_Value(track, 'IP_TRACKNUMBER')) - 1
  local _, name = reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', '', false)
  if not name or name == '' then
    local filename
    local ok, fn = pcall(reaper.GetMediaSourceFileName, source, '')
    if ok then filename = fn end
    name = filename and filename:match('([^/\\]+)$') or ''
  end
  return {
    item = item,
    take = take,
    source = source,
    channels = ch,
    position = pos,
    length = len,
    track = track,
    track_index = track_index,
    name = name,
    playrate = playrate,
    startoffs = soffs,
    preserve_pitch = preserve_pitch,
    pitch = pitch,
  }
end

function M.get_selected_source()
  if not reaper then return nil, 'err_no_project' end
  local count = reaper.CountSelectedMediaItems(0)
  if count == 0 then return nil, 'err_no_item' end
  if count > 1 then return nil, 'err_many_items' end
  return describe_audio_item(reaper.GetSelectedMediaItem(0, 0))
end

function M.get_project_tempo()
  if reaper.Master_GetTempo then return reaper.Master_GetTempo() end
  return 120
end

function M.get_project_phase(position)
  local qn = reaper.TimeMap2_timeToQN(0, position or 0)
  local phase = qn % 0.25
  if phase > 0.125 then phase = phase - 0.25 end
  return phase
end

function M.source_for_time_selection(src)
  if not reaper.GetSet_LoopTimeRange2 then return nil, 'err_time_selection_api' end
  local ok, start_time, end_time = pcall(reaper.GetSet_LoopTimeRange2, 0, false, false, 0, 0, false)
  if not ok or not start_time or not end_time or end_time <= start_time then
    return nil, 'err_no_time_selection'
  end
  local start_pos = math.max(src.position, start_time)
  local end_pos = math.min(src.position + src.length, end_time)
  if end_pos - start_pos < 0.05 then return nil, 'err_selection_outside_item' end
  local cropped = {}
  for k, v in pairs(src) do cropped[k] = v end
  cropped.position = start_pos
  cropped.length = end_pos - start_pos
  return cropped
end

function M.select_first_audio_item()
  local tracks = reaper.CountTracks(0)
  for ti = 0, tracks - 1 do
    local track = reaper.GetTrack(0, ti)
    local items = reaper.CountTrackMediaItems(track)
    for ii = 0, items - 1 do
      local item = reaper.GetTrackMediaItem(track, ii)
      local take = reaper.GetActiveTake(item)
      if take and not reaper.TakeIsMIDI(take) then
        reaper.SelectAllMediaItems(0, false)
        reaper.SetMediaItemSelected(item, true)
        return item
      end
    end
  end
  return nil
end

function M.read_take_audio(src, target_rate, on_progress)
  target_rate = target_rate or 11025
  -- Audio accessor timestamps are project-time seconds. D_STARTOFFS is the
  -- offset into the underlying media file and must not be used here.
  local playrate = src.playrate or 1
  local accessor_rate = math.max(1, math.floor(target_rate / playrate + 0.5))
  local effective_rate = accessor_rate * playrate
  local start = src.position or 0
  local accessor = reaper.CreateTakeAudioAccessor(src.take)
  if not accessor then return nil, 'err_no_audio' end
  local total = math.max(1, math.ceil(src.length * target_rate))
  local chunk = 16384
  local ch = math.min(2, src.channels)
  local buf = reaper.new_array(chunk * ch)
  local samples = {}
  local read = 0
  local err = nil
  local first_ret = nil
  local neg_ret = nil
  while read < total do
    local count = math.min(chunk, total - read)
    local ret = reaper.GetAudioAccessorSamples(
      accessor,
      accessor_rate,
      ch,
      start + read / accessor_rate,
      count,
      buf
    )
    if first_ret == nil then first_ret = ret end
    if type(ret) ~= 'number' then
      err = string.format(
        'err_no_audio: ret_type=%s read=%d total=%d ch=%d count=%d rate=%d playrate=%s',
        type(ret),
        read,
        total,
        ch,
        count,
        accessor_rate,
        tostring(playrate)
      )
      break
    end
    if ret < 0 then err = 'err_no_audio'; neg_ret = ret; break end
    local base = read
    if ch == 1 then
      for i = 1, count do samples[base + i] = buf[i] end
    else
      for i = 0, count - 1 do
        samples[base + i + 1] = (buf[i * ch + 1] + buf[i * ch + 2]) * 0.5
      end
    end
    read = read + count
    if on_progress then on_progress(read / total) end
  end
  local state = reaper.AudioAccessorValidateState(accessor)
  reaper.DestroyAudioAccessor(accessor)
  if err then return nil, string.format('err_no_audio: read=%d/%d first_ret=%s neg_ret=%s state=%s', read, total, tostring(first_ret), tostring(neg_ret), tostring(state)) end
  return samples, nil, effective_rate
end

function M.pitch_offset(src)
  local playrate = src.playrate or 1
  local offset = src.pitch or 0
  if math.abs(playrate - 1) > 1e-4 and src.preserve_pitch then
    offset = offset - 12 * math.log(playrate) / math.log(2)
  end
  return offset
end

function M.analyze_source(src, opts, on_progress)
  local bpm = opts and opts.project_bpm or M.get_project_tempo()
  local phase = opts and opts.project_phase or M.get_project_phase(src.position)
  local samples, err, rate = M.read_take_audio(src, 11025)
  if not samples then return nil, err end
  if on_progress then on_progress('stage_read', 0.55) end
  local a, aerr = analyze.analyze_samples(samples, rate or 11025, {
    project_bpm = bpm,
    project_phase = phase,
    tempo_mode = opts and opts.tempo_mode or 'auto',
    sensitivity = opts and opts.sensitivity or 55,
    input = opts and opts.input or 'auto',
    pitch_offset = M.pitch_offset(src),
    pitch_lag_scale = src.playrate or 1,
    max_pitch_notes = 500,
    progress = function(p)
      if not on_progress then return end
      local stage = 'stage_pitch'
      if p < 0.5 then stage = 'stage_features'
      elseif p < 0.65 then stage = 'stage_tempo' end
      on_progress(stage, 0.5 + p * 0.45)
    end,
  })
  if not a then return nil, aerr end
  if on_progress then on_progress('stage_build', 0.97) end
  return a
end

function M.generate_parts(a, s)
  local user_maps = s.user_maps or {}
  local drums = nil
  local bass_events = nil
  local key_events = nil
  if s.drums and s.drums.enabled then
    local ds = util.copy(s.drums)
    ds.user_maps = user_maps
    ds.variation_seed = s.variation_seed
    ds.variation_index = s.variation_index
    drums = patterns.generate(a, ds)
  end
  if s.bass and s.bass.enabled then
    local bs = util.copy(s.bass)
    bs.variation_seed = s.variation_seed
    bs.variation_index = s.variation_index
    bass_events = bass.generate(a, bs)
  end
  if s.keys and s.keys.enabled then
    local key_analysis = a
    if s.bass and s.bass.key_mode == 'override' then
      key_analysis = util.copy(a)
      key_analysis.key_root = s.bass.key_root
      key_analysis.key_mode = s.bass.scale
      key_analysis.chords = nil
    end
    local key_settings = util.copy(s.keys)
    key_settings.variation_seed = s.variation_seed
    key_events = keys.generate(key_analysis, key_settings)
  end
  return drums, bass_events, key_events
end

local function note_time(a, src, beat)
  return src.position + beat * a.beat_len
end

local function insert_notes(take, a, src, events, is_bass)
  local item = reaper.GetMediaItemTake_Item(take)
  local item_pos = reaper.GetMediaItemInfo_Value(item, 'D_POSITION')
  local qn_start = reaper.TimeMap2_timeToQN(0, item_pos)
  local note_count = 0
  for _, e in ipairs(events) do
    local t0 = note_time(a, src, e.beat)
    local dur_beats = e.length or (is_bass and 0.25 or 0.1)
    local t1 = t0 + dur_beats * a.beat_len
    if t0 >= item_pos - 0.001 then
      local q0 = reaper.TimeMap2_timeToQN(0, math.max(t0, item_pos))
      local q1 = reaper.TimeMap2_timeToQN(0, t1)
      local ppq0 = math.floor((q0 - qn_start) * PPQ + 0.5)
      local ppq1 = math.floor((q1 - qn_start) * PPQ + 0.5)
      if ppq0 < 0 then ppq0 = 0 end
      if ppq1 <= ppq0 then ppq1 = ppq0 + 1 end
      local pitch = math.floor(e.pitch or 0)
      if pitch >= 0 and pitch <= 127 then
        reaper.MIDI_InsertNote(take, false, false, ppq0, ppq1, 0, pitch, e.velocity or 100, false)
        note_count = note_count + 1
      end
    end
  end
  reaper.MIDI_Sort(take)
  return note_count
end

local function make_output_track(src, index, name, color)
  reaper.InsertTrackAtIndex(index, true)
  local track = reaper.GetTrack(0, index)
  reaper.GetSetMediaTrackInfo_String(track, 'P_NAME', name, true)
  if color then
    local native = reaper.ColorToNative(color[1], color[2], color[3])
    if native then
      reaper.SetMediaTrackInfo_Value(track, 'I_CUSTOMCOLOR', native | 0x1000000)
    end
  end
  return track
end

local function set_track_tag(track, key, value)
  if not reaper.GetSetMediaTrackInfo_String then return end
  pcall(reaper.GetSetMediaTrackInfo_String, track, 'P_EXT:ReaMidiValhalla.' .. key, tostring(value or ''), true)
end

local function get_track_tag(track, key)
  if not reaper.GetSetMediaTrackInfo_String then return '' end
  local ok, retval, value = pcall(reaper.GetSetMediaTrackInfo_String, track, 'P_EXT:ReaMidiValhalla.' .. key, '', false)
  return ok and retval and value or ''
end

local function source_guid(src)
  if not src or not src.item or not reaper.GetSetMediaItemInfo_String then return '' end
  local ok, retval, guid = pcall(reaper.GetSetMediaItemInfo_String, src.item, 'GUID', '', false)
  return ok and retval and guid or ''
end

local function tag_output_track(track, src, s, part)
  set_track_tag(track, 'SourceGUID', source_guid(src))
  set_track_tag(track, 'Part', part)
  set_track_tag(track, 'Batch', s.generation_id or '')
  set_track_tag(track, 'VariationIndex', s.variation_index or 0)
  set_track_tag(track, 'VariationBaseSeed', s.variation_base_seed or s.variation_seed or 0)
end

local function add_fx(track, fx)
  if not fx or fx == '' then return false end
  local full = type(fx) == 'table' and fx.full or fx
  local display = type(fx) == 'table' and fx.display or nil
  local idx = reaper.TrackFX_AddByName(track, full, false, -1)
  if idx and idx >= 0 then return true end
  if display and display ~= '' then
    idx = reaper.TrackFX_AddByName(track, display, false, -1)
    if idx and idx >= 0 then return true end
  end
  return false
end

function M.create_outputs(a, s, target_fx_drums, target_fx_bass, src)
  local lang = s.lang or 'ru'
  local drums, bass_events, key_events = M.generate_parts(a, s)
  local has_drums = drums and #drums > 0
  local has_bass = bass_events and #bass_events > 0
  local has_keys = key_events and #key_events > 0
  if not has_drums and not has_bass and not has_keys then return nil, 'err_no_events' end
  if not src then return nil, 'err_no_item' end
  local idx = src.track_index + 1
  local created = { drums = nil, bass = nil, keys = nil, fx_drums = false, fx_bass = false }
  reaper.Undo_BeginBlock2(0)
  reaper.PreventUIRefresh(1)
  local ok, err = pcall(function()
    if has_drums then
      local track = make_output_track(src, idx, i18n.t(lang, 'track_drums'), { 218, 138, 54 })
      created.drums = track
      tag_output_track(track, src, s, 'drums')
      created.fx_drums = add_fx(track, target_fx_drums)
      local item = reaper.CreateNewMIDIItemInProj(track, src.position, src.position + src.length, false)
      local take = item and reaper.GetActiveTake(item)
      if not item or not take then error('err_write_midi') end
      reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', i18n.t(lang, 'item_drums'), true)
      created.drums_notes = insert_notes(take, a, src, drums, false)
      reaper.UpdateItemInProject(item)
      idx = idx + 1
    end
    if has_bass then
      local track = make_output_track(src, idx, i18n.t(lang, 'track_bass'), { 58, 132, 214 })
      created.bass = track
      tag_output_track(track, src, s, 'bass')
      created.fx_bass = add_fx(track, target_fx_bass)
      local item = reaper.CreateNewMIDIItemInProj(track, src.position, src.position + src.length, false)
      local take = item and reaper.GetActiveTake(item)
      if not item or not take then error('err_write_midi') end
      reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', i18n.t(lang, 'item_bass'), true)
      created.bass_notes = insert_notes(take, a, src, bass_events, true)
      reaper.UpdateItemInProject(item)
      idx = idx + 1
    end
    if has_keys then
      local track = make_output_track(src, idx, i18n.t(lang, 'track_keys'), { 145, 98, 210 })
      created.keys = track
      tag_output_track(track, src, s, 'keys')
      local item = reaper.CreateNewMIDIItemInProj(track, src.position, src.position + src.length, false)
      local take = item and reaper.GetActiveTake(item)
      if not item or not take then error('err_write_midi') end
      reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', i18n.t(lang, 'item_keys'), true)
      created.keys_notes = insert_notes(take, a, src, key_events, false)
      reaper.UpdateItemInProject(item)
    end
  end, nil)
  reaper.PreventUIRefresh(-1)
  if ok then
    reaper.Undo_EndBlock2(0, i18n.t(lang, 'undo_label'), -1)
    reaper.UpdateArrange()
  else
    reaper.Undo_EndBlock2(0, i18n.t(lang, 'undo_label') .. ' (failed)', -1)
    reaper.Undo_DoUndo2(0)
    return nil, err
  end
  return created
end

local function find_midi_item(track, src)
  if not track then return nil end
  if reaper.ValidatePtr2 and not reaper.ValidatePtr2(0, track, 'MediaTrack*') then return nil end
  for i = 0, reaper.CountTrackMediaItems(track) - 1 do
    local item = reaper.GetTrackMediaItem(track, i)
    local pos = reaper.GetMediaItemInfo_Value(item, 'D_POSITION')
    local len = reaper.GetMediaItemInfo_Value(item, 'D_LENGTH')
    local take = reaper.GetActiveTake(item)
    if take and reaper.TakeIsMIDI(take)
      and math.abs(pos - src.position) < 0.001
      and math.abs(len - src.length) < 0.001 then
      return item, take
    end
  end
  return nil
end

local function output_part(track)
  local tagged = get_track_tag(track, 'Part')
  if tagged == 'drums' or tagged == 'bass' or tagged == 'keys' then return tagged end
  local _, name = reaper.GetSetMediaTrackInfo_String(track, 'P_NAME', '', false)
  for _, lang in ipairs({ 'ru', 'en' }) do
    for _, part in ipairs({ 'drums', 'bass', 'keys' }) do
      if name == i18n.t(lang, 'track_' .. part) then return part end
    end
  end
  return nil
end

local function find_part_midi_item(track, part, src)
  if not track then return nil end
  for i = 0, reaper.CountTrackMediaItems(track) - 1 do
    local item = reaper.GetTrackMediaItem(track, i)
    local pos = reaper.GetMediaItemInfo_Value(item, 'D_POSITION')
    local len = reaper.GetMediaItemInfo_Value(item, 'D_LENGTH')
    local take = reaper.GetActiveTake(item)
    if take and reaper.TakeIsMIDI(take) then
      local _, take_name = reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', '', false)
      local known_take = false
      for _, lang in ipairs({ 'ru', 'en' }) do
        if take_name == i18n.t(lang, 'item_' .. part) then known_take = true end
      end
      if known_take and pos >= src.position - 0.001
        and pos + len <= src.position + src.length + 0.001 then
        return item, take, pos, len
      end
    end
  end
  return nil
end

function M.find_outputs_for_source(src)
  if not src or not src.item then return nil end
  local guid = source_guid(src)
  local groups, legacy = {}, {}
  local track_count = reaper.CountTracks(0)
  local first_output_index = (src.track_index or -1) + 1
  for index = 0, track_count - 1 do
    local track = reaper.GetTrack(0, index)
    local part = output_part(track)
    if part then
      local track_guid = get_track_tag(track, 'SourceGUID')
      local item, _, item_position, item_length
      if guid ~= '' and track_guid == guid then
        item, _, item_position, item_length = find_part_midi_item(track, part, src)
      elseif track_guid == '' and index >= first_output_index then
        item, _, item_position, item_length = find_part_midi_item(track, part, src)
      end
      if item then
        if guid ~= '' and track_guid == guid then
          local batch = get_track_tag(track, 'Batch')
          local key = batch ~= '' and ('batch:' .. batch) or ('track:' .. tostring(track))
          local group = groups[key] or { index = index, created = {} }
          group.index = math.min(group.index, index)
          group.created[part] = track
          group.variation_index = tonumber(get_track_tag(track, 'VariationIndex')) or group.variation_index
          group.variation_base_seed = tonumber(get_track_tag(track, 'VariationBaseSeed')) or group.variation_base_seed
          group.batch = batch
          group.source_position = item_position
          group.source_length = item_length
          groups[key] = group
        elseif track_guid == '' and index >= first_output_index then
          legacy[#legacy + 1] = { index = index, part = part, track = track, position = item_position, length = item_length }
        end
      end
    end
  end

  local selected
  for _, group in pairs(groups) do
    if not selected or group.index < selected.index then selected = group end
  end
  if selected then
    return selected.created, {
      variation_index = selected.variation_index or 0,
      variation_base_seed = selected.variation_base_seed or 0,
      batch = selected.batch or '',
      source_position = selected.source_position,
      source_length = selected.source_length,
    }
  end

  -- Older ReaMidiValhalla tracks do not have source metadata. They are
  -- immediately below the source track, so only adopt that contiguous set.
  local old_group = { created = {} }
  local expected_index = first_output_index
  for _, candidate in ipairs(legacy) do
    if candidate.index < expected_index then
      -- Ignore earlier unrelated tracks.
    elseif candidate.index == expected_index then
      if old_group.created[candidate.part] then break end
      old_group.created[candidate.part] = candidate.track
      old_group.source_position = candidate.position
      old_group.source_length = candidate.length
      expected_index = expected_index + 1
    else
      break
    end
  end
  if next(old_group.created) then
    return old_group.created, {
      variation_index = 0, variation_base_seed = 0, batch = '',
      source_position = old_group.source_position, source_length = old_group.source_length,
    }
  end
  return nil
end

function M.get_source_for_selected_output()
  if not reaper or reaper.CountSelectedMediaItems(0) ~= 1 then return nil end
  local output_item = reaper.GetSelectedMediaItem(0, 0)
  local output_take = output_item and reaper.GetActiveTake(output_item)
  if not output_take or not reaper.TakeIsMIDI(output_take) then return nil end
  local output_track = reaper.GetMediaItem_Track(output_item)
  if not output_part(output_track) then return nil end
  local guid = get_track_tag(output_track, 'SourceGUID')
  if guid ~= '' and reaper.GetSetMediaItemInfo_String then
    for ti = 0, reaper.CountTracks(0) - 1 do
      local track = reaper.GetTrack(0, ti)
      for ii = 0, reaper.CountTrackMediaItems(track) - 1 do
        local item = reaper.GetTrackMediaItem(track, ii)
        local take = reaper.GetActiveTake(item)
        if take and not reaper.TakeIsMIDI(take) then
          local ok, retval, item_guid = pcall(reaper.GetSetMediaItemInfo_String, item, 'GUID', '', false)
          if ok and retval and item_guid == guid then
            local src = describe_audio_item(item)
            if src then
              src.position = reaper.GetMediaItemInfo_Value(output_item, 'D_POSITION')
              src.length = reaper.GetMediaItemInfo_Value(output_item, 'D_LENGTH')
              return src
            end
          end
        end
      end
    end
  end

  -- Legacy generated tracks were inserted directly below their source track.
  local track_number = reaper.GetMediaTrackInfo_Value(output_track, 'IP_TRACKNUMBER') or 0
  local source_track = track_number > 1 and reaper.GetTrack(0, math.floor(track_number) - 2) or nil
  if source_track then
    local out_pos = reaper.GetMediaItemInfo_Value(output_item, 'D_POSITION')
    local out_end = out_pos + reaper.GetMediaItemInfo_Value(output_item, 'D_LENGTH')
    for ii = 0, reaper.CountTrackMediaItems(source_track) - 1 do
      local item = reaper.GetTrackMediaItem(source_track, ii)
      local take = reaper.GetActiveTake(item)
      local pos = reaper.GetMediaItemInfo_Value(item, 'D_POSITION')
      local finish = pos + reaper.GetMediaItemInfo_Value(item, 'D_LENGTH')
      if take and not reaper.TakeIsMIDI(take) and pos <= out_pos + 0.001 and finish >= out_end - 0.001 then
        local src = describe_audio_item(item)
        if src then
          src.position = out_pos
          src.length = out_end - out_pos
          return src
        end
      end
    end
  end
  return nil
end

local function persist_output_metadata(created, src, s)
  for _, part in ipairs({ 'drums', 'bass', 'keys' }) do
    if created[part] then tag_output_track(created[part], src, s, part) end
  end
end

local function replace_track_notes(track, src, a, events, is_bass)
  local item, take = find_midi_item(track, src)
  if not item or not take then error('err_variation_item') end
  local ok, note_count = reaper.MIDI_CountEvts(take)
  if not ok then error('err_write_midi') end
  for i = note_count - 1, 0, -1 do
    if not reaper.MIDI_DeleteNote(take, i) then error('err_write_midi') end
  end
  local count = insert_notes(take, a, src, events or {}, is_bass)
  reaper.UpdateItemInProject(item)
  return count
end

function M.update_outputs(a, s, created, src)
  if not a or not created or not src then return nil, 'err_variation_unavailable' end
  local drums, bass_events, key_events = M.generate_parts(a, s)
  local lang = s.lang or 'ru'
  reaper.Undo_BeginBlock2(0)
  reaper.PreventUIRefresh(1)
  local ok, err = pcall(function()
    persist_output_metadata(created, src, s)
    if created.drums then created.drums_notes = replace_track_notes(created.drums, src, a, drums, false) end
    if created.bass then created.bass_notes = replace_track_notes(created.bass, src, a, bass_events, true) end
    if created.keys then created.keys_notes = replace_track_notes(created.keys, src, a, key_events, false) end
  end)
  reaper.PreventUIRefresh(-1)
  if ok then
    reaper.Undo_EndBlock2(0, i18n.t(lang, 'undo_variation'), -1)
    reaper.UpdateArrange()
  else
    reaper.Undo_EndBlock2(0, i18n.t(lang, 'undo_variation') .. ' (failed)', -1)
    reaper.Undo_DoUndo2(0)
    return nil, err
  end
  return created
end

local function parse_vst_ini(path, out, seen)
  local f = io.open(path, 'r')
  if not f then return end
  for line in f:lines() do
    local file, rest = line:match('^([^=]+)=(.*)$')
    if file and rest and rest ~= '' then
      local display = rest:match('([^,]*)$')
      if display then
        display = trim(display)
        if display ~= '' then
          local is_inst = display:find('!!!VSTi', 1, true) ~= nil
          display = trim(display:gsub('!!!.*$', ''))
          if display ~= '' then
            local ext = file:match('%.([^.]+)$')
            local prefix
            if ext == 'vst3' then
              prefix = is_inst and 'VST3i' or 'VST3'
            else
              prefix = is_inst and 'VSTi' or 'VST'
            end
            local full = prefix .. ': ' .. display
            if not seen[full] then
              seen[full] = true
              out[#out + 1] = {
                full = full,
                display = display,
                instrument = is_inst,
                path = file,
              }
            end
          end
        end
      end
    end
  end
  f:close()
end

function M.installed_fx()
  local out = {}
  local seen = {}
  local res = reaper.GetResourcePath()
  parse_vst_ini(res .. '/reaper-vstplugins64.ini', out, seen)
  parse_vst_ini(res .. '/reaper-vstplugins.ini', out, seen)
  table.sort(out, function(a, b)
    if a.instrument ~= b.instrument then return a.instrument and not b.instrument end
    return a.display:lower() < b.display:lower()
  end)
  return out
end

return M
