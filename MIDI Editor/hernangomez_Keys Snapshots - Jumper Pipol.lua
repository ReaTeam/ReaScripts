-- @description Keys Snapshots - Jumper Pipol
-- @author Hernan Gomez
-- @version 1.0
-- @changelog Initial release
-- @provides [main=main] .
-- @about
--   # Keys snapshots
--
--   Store mixes for four instrument tracks and recall each mix from a MIDI button.
--
--   Each snapshot remembers, for every instrument, whether it is muted and where its fader sits. Recall sets the track mute, the track fader, and the track sends. The bus fader, such as `- Keys`, stays where you left it. With REAPER's default post-fader sends, those instrument faders are the mix hitting the bus.
--
--   Snapshots are saved in the project.
--
--   ## Requirements
--
--   Install **ReaImGui: ReaScript binding for Dear ImGui** from ReaPack (0.9 or newer), then restart REAPER. The ReaImGui markdown and documentation packages are not required.
--
--   [SWS](https://www.sws-extension.org/) is optional. When it is installed, turning an instrument off sends note-off and all-sounds-off to that track first, so a key you already released cannot keep ringing.
--
--   ## Install
--
--   After this package is in ReaPack:
--
--   1. Extensions > ReaPack > Synchronize packages
--   2. Extensions > ReaPack > Browse packages
--   3. Search for **Keys snapshots** and install it
--   4. Actions > Show action list, find **Keys snapshots**, and run it
--
--   Leave the window open while playing. You can dock it. Closing it stops MIDI recall.
--
--   ## Set up the tracks
--
--   On first launch the script looks for tracks named `organ`, `piano`, `keys`, and `synth`. If a name differs, pick the track in that slot, or click **Find organ / piano / keys / synth**.
--
--   ## Make a snapshot
--
--   1. On the mixer, mute the instruments you do not want and set the faders.
--   2. Select a slot. The first three start out named Organ, Keys + Piano, and All four.
--   3. Click **Capture mixer**.
--
--   You can also edit the slot in the window. **100% is 0 dB.** Type **40** and **60** in the percent boxes for a 40/60 balance. Those two add up to about 0 dB at the bus input, before the bus fader, when both notes sound together. For all four instruments, lower the percents until the line under the faders is around 0 dB or below, then watch the bus meter.
--
--   **Hear edits** moves the real faders while you drag. Leave it off while performing.
--
--   An empty slot does nothing when recalled, so an unused button will not mute the rig.
--
--   Double-click a row to recall it. The `*` marks the last snapshot that was recalled.
--
--   ## MIDI
--
--   Click **Assign CC 20-29** to map snapshot 1 to CC 20, snapshot 2 to CC 21, and so on. Or select a slot, click **Learn CC**, and press a button.
--
--   The button should send a value of 64 or higher on press and a lower value on release. CC `-1` means the slot has no button. Enable the controller under Preferences > Audio > MIDI Devices. No track has to be record-armed.
--
--   ## More than 10 snapshots
--
--   Raise `SNAPSHOT_COUNT` at the top of the script. The limit is 32.

-- @description Keys snapshots: instrument mutes and faders, recalled by MIDI CC
-- @version 1.0
-- @about
--   Stores mixes for four instrument tracks (mute + fader). Recall a mix
--   from the window or from a MIDI CC button. Meant for a keys rig whose
--   instruments feed a bus such as "- Keys".
--
--   Requires the ReaPack package "ReaImGui: ReaScript binding for Dear ImGui"
--   (0.9 or newer). The markdown and documentation packages are not required.
--   Restart REAPER after installing it.
--
--   Snapshot count, the CC press threshold, and the default track names
--   are the constants just below this header.

local SNAPSHOT_COUNT = 10
local CC_THRESHOLD = 64          -- a press is a value at or above this
local CC_RETRIGGER_GAP = 0.2     -- seconds; buttons that only send 127
local FIRST_CC = 20              -- "Assign CC 20-29" starts here
local DEFAULT_TRACK_NAMES = { "organ", "piano", "keys", "synth" }
local SLOT_LABELS = { "Organ", "Piano", "Keys", "Synth" }
local SLOT_SHORT = { "Org", "Pno", "Key", "Syn" }

local EXT = "KeysSnapshots"
local DATA_KEY = "data"
local TOKEN_KEY = "token"

if SNAPSHOT_COUNT < 1 then SNAPSHOT_COUNT = 1 end
if SNAPSHOT_COUNT > 32 then SNAPSHOT_COUNT = 32 end

local ctx
local token
local snapshots
local track_guids
local selected = 1
local hear_edits = false
local learn_index = nil
local last_recalled = nil
local status_text = ""
local last_midi_text = ""
local last_midi_ts = 0
local arm_at = 0
local cc_memory = {}
local loaded_proj = nil
local loading = false

local TABLE_FLAGS, CHILD_FLAGS, SPAN_FLAGS
local COL_BUTTON, COL_BUTTON_HOVER, COL_BUTTON_ACTIVE

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function format_num(n)
  -- REAPER on a comma-decimal locale can make string.format emit "1,5".
  local s = string.format("%.6f", n)
  return (s:gsub(",", "."))
end

local function parse_num(s)
  if not s or s == "" then return nil end
  return tonumber((s:gsub(",", ".")))
end

local function vol_to_db(vol)
  if type(vol) ~= "number" or vol <= 1e-10 then return -150 end
  return 20 * math.log(vol, 10)
end

local function db_to_vol(db)
  if db <= -150 then return 0 end
  return 10 ^ (db / 20)
end

local function safe_vol(vol)
  if type(vol) ~= "number" or vol ~= vol or vol == math.huge or vol < 0 then
    return 1
  end
  if vol > 10 then return 10 end -- about +20 dB
  return vol
end

local function default_snapshot(i)
  local names = { "Organ", "Keys + Piano", "All four" }
  local inst = {}
  for k = 1, 4 do
    inst[k] = { mute = true, vol = 1 }
  end
  return {
    name = names[i] or ("Snapshot " .. i),
    cc = -1,
    ch = 0,
    stored = false,
    inst = inst,
  }
end

local function reset_slots()
  snapshots = {}
  for i = 1, SNAPSHOT_COUNT do
    snapshots[i] = default_snapshot(i)
  end
  track_guids = { "", "", "", "" }
  selected = 1
  learn_index = nil
  last_recalled = nil
end

local function track_name_of(tr)
  if not tr then return "" end
  local ok, name = reaper.GetTrackName(tr)
  if not ok or not name then return "" end
  return name
end

local function track_caption(tr)
  if not tr then return "(none)" end
  local num = math.floor(reaper.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER") or 0)
  local name = track_name_of(tr)
  if name == "" then name = "(unnamed)" end
  return string.format("%d. %s", num, name)
end

local function find_track_by_guid(guid)
  if not guid or guid == "" then return nil end
  local count = reaper.CountTracks(0)
  for i = 0, count - 1 do
    local tr = reaper.GetTrack(0, i)
    if tr and reaper.GetTrackGUID(tr) == guid then
      return tr
    end
  end
  return nil
end

local function find_track_by_name(want)
  want = trim(want):lower()
  if want == "" then return nil end
  local count = reaper.CountTracks(0)
  for i = 0, count - 1 do
    local tr = reaper.GetTrack(0, i)
    if track_name_of(tr):lower() == want then
      return tr
    end
  end
  return nil
end

local function resolve_track(i)
  return find_track_by_guid(track_guids[i])
end

local function slot_caption(i)
  local tr = resolve_track(i)
  if tr then
    local name = track_name_of(tr)
    if name ~= "" then return name end
    return track_caption(tr)
  end
  if track_guids[i] ~= "" then
    return SLOT_LABELS[i] .. " (missing)"
  end
  return SLOT_LABELS[i] .. " (no track)"
end

local function serialize()
  local lines = { "v1" }
  lines[#lines + 1] = "tracks\t" .. table.concat(track_guids, "\t")
  for i, s in ipairs(snapshots) do
    local mutes, vols = {}, {}
    for k = 1, 4 do
      mutes[k] = s.inst[k].mute and "1" or "0"
      vols[k] = format_num(safe_vol(s.inst[k].vol))
    end
    local name = trim(s.name):gsub("[\t\r\n]", " "):sub(1, 64)
    if name == "" then name = "Snapshot " .. i end
    lines[#lines + 1] = table.concat({
      "s",
      tostring(i),
      name,
      tostring(s.cc or -1),
      tostring(s.ch or 0),
      s.stored and "1" or "0",
      table.concat(mutes, ","),
      table.concat(vols, ","),
    }, "\t")
  end
  return table.concat(lines, "\n")
end

local function split_tab(line)
  local out = {}
  local start = 1
  while true do
    local a, b = line:find("\t", start, true)
    if not a then
      out[#out + 1] = line:sub(start)
      break
    end
    out[#out + 1] = line:sub(start, a - 1)
    start = b + 1
  end
  return out
end

local function split_comma(s)
  local out = {}
  local start = 1
  s = s or ""
  while true do
    local a, b = s:find(",", start, true)
    if not a then
      out[#out + 1] = s:sub(start)
      break
    end
    out[#out + 1] = s:sub(start, a - 1)
    start = b + 1
  end
  return out
end

local function parse_state(blob)
  for line in blob:gmatch("[^\n]+") do
    line = line:gsub("\r", "")
    local f = split_tab(line)
    if f[1] == "tracks" then
      for i = 1, 4 do
        track_guids[i] = f[i + 1] or ""
      end
    elseif f[1] == "s" then
      local index = tonumber(f[2] or "")
      local s = index and snapshots[index]
      if s then
        local name = trim(f[3] or ""):gsub("[\t\r\n]", " "):sub(1, 64)
        if name ~= "" then s.name = name end
        s.cc = math.max(-1, math.min(127, tonumber(f[4] or "") or -1))
        s.ch = math.max(0, math.min(16, tonumber(f[5] or "") or 0))
        s.stored = f[6] == "1"
        local mutes = split_comma(f[7] or "")
        local vols = split_comma(f[8] or "")
        for k = 1, 4 do
          s.inst[k].mute = mutes[k] == "1"
          s.inst[k].vol = safe_vol(parse_num(vols[k]) or 1)
        end
      end
    end
  end
end

local function save_state()
  if loading then return end
  reaper.SetProjExtState(0, EXT, DATA_KEY, serialize())
  reaper.MarkProjectDirty(0)
end

local function autodetect()
  local missing = {}
  for i, name in ipairs(DEFAULT_TRACK_NAMES) do
    local tr = find_track_by_name(name)
    if tr then
      track_guids[i] = reaper.GetTrackGUID(tr)
    else
      missing[#missing + 1] = name
    end
  end
  return missing
end

local function arm_midi()
  local retval, buf, ts = reaper.MIDI_GetRecentInputEvent(0)
  if retval and retval > 0 and ts then
    last_midi_ts = ts
  end
  arm_at = reaper.time_precise() + 0.3
  cc_memory = {}
  learn_index = nil
end

local function load_state()
  loading = true
  reset_slots()
  hear_edits = false
  local retval, blob = reaper.GetProjExtState(0, EXT, DATA_KEY)
  if retval > 0 and blob and blob ~= "" then
    local ok, err = pcall(parse_state, blob)
    if ok then
      status_text = "Snapshots loaded from this project."
    else
      reset_slots()
      status_text = "Could not read saved snapshots. Starting empty."
      reaper.ShowConsoleMsg("Keys snapshots load error: " .. tostring(err) .. "\n")
    end
  else
    local missing = autodetect()
    if #missing == 0 then
      status_text = "Found organ, piano, keys, and synth. Set a mix, then capture it."
    elseif #missing == 4 then
      status_text = "Pick the four instrument tracks above, or name them organ, piano, keys, and synth."
    else
      status_text = "Could not find: " .. table.concat(missing, ", ")
    end
  end
  if selected < 1 or selected > #snapshots then selected = 1 end
  loaded_proj = reaper.EnumProjects(-1)
  loading = false
  arm_midi()
end

local notes_off_cmd, sounds_off_cmd

local function note_commands()
  if notes_off_cmd == nil then
    notes_off_cmd = reaper.NamedCommandLookup("_S&M_CC123_SEL_TRACKS") or 0
    sounds_off_cmd = reaper.NamedCommandLookup("_S&M_CC120_SEL_TRACKS") or 0
  end
  return notes_off_cmd, sounds_off_cmd
end

-- Muting a track does not tell the synth the key came up. If the note-off
-- arrives while the track is muted, the plugin keeps the note forever.
-- SWS can send note-off and all-sounds-off to one track. Selection is restored.
local function release_notes(tr)
  local off_cmd, sound_cmd = note_commands()
  if off_cmd == 0 and sound_cmd == 0 then return end
  local count = reaper.CountTracks(0)
  local selected = {}
  for i = 0, count - 1 do
    selected[i] = reaper.IsTrackSelected(reaper.GetTrack(0, i))
  end
  reaper.SetOnlyTrackSelected(tr)
  if off_cmd ~= 0 then reaper.Main_OnCommand(off_cmd, 0) end
  if sound_cmd ~= 0 then reaper.Main_OnCommand(sound_cmd, 0) end
  for i = 0, count - 1 do
    reaper.SetTrackSelected(reaper.GetTrack(0, i), selected[i])
  end
end

local function set_track_mute(tr, mute)
  local is_muted = reaper.GetMediaTrackInfo_Value(tr, "B_MUTE") > 0
  if is_muted ~= mute then
    -- Call only when the state differs, so this is correct whether the
    -- API sets mute or toggles it.
    reaper.CSurf_OnMuteChange(tr, mute and 1 or 0)
  end
end

local function set_sends_muted(tr, mute)
  local sends = reaper.GetTrackNumSends(tr, 0)
  for s = 0, sends - 1 do
    reaper.SetTrackSendInfo_Value(tr, 0, s, "B_MUTE", mute and 1 or 0)
  end
end

local function apply_inst(i, inst)
  local tr = resolve_track(i)
  if not tr then return false end
  reaper.CSurf_OnVolumeChange(tr, safe_vol(inst.vol), false)
  local was_muted = reaper.GetMediaTrackInfo_Value(tr, "B_MUTE") > 0
  if inst.mute then
    -- Release while the synth is still processing, then cut track and sends.
    if not was_muted then release_notes(tr) end
    set_sends_muted(tr, true)
    set_track_mute(tr, true)
  else
    if was_muted then release_notes(tr) end
    set_track_mute(tr, false)
    set_sends_muted(tr, false)
    -- Again after unmute, in case mute had stopped the plugin from hearing MIDI.
    if was_muted then release_notes(tr) end
  end
  return true
end

local function apply_snapshot(index)
  local s = snapshots[index]
  local missing = {}
  reaper.PreventUIRefresh(1)
  for i = 1, 4 do
    if resolve_track(i) then
      apply_inst(i, s.inst[i])
    elseif track_guids[i] ~= "" then
      missing[#missing + 1] = SLOT_LABELS[i]
    end
  end
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  return missing
end

local function recall(index)
  local s = snapshots[index]
  if not s or not s.stored then
    local name = s and s.name or ("Snapshot " .. index)
    status_text = string.format("\"%s\" is empty. Capture a mix before recalling it.", name)
    return false
  end
  local missing = apply_snapshot(index)
  last_recalled = index
  selected = index
  if #missing > 0 then
    status_text = string.format("Recalled \"%s\". Missing tracks: %s.", s.name, table.concat(missing, ", "))
  else
    status_text = string.format("Recalled \"%s\".", s.name)
  end
  return true
end

local function capture(index)
  local s = snapshots[index]
  local found = 0
  for i = 1, 4 do
    local tr = resolve_track(i)
    if tr then
      s.inst[i].vol = safe_vol(reaper.GetMediaTrackInfo_Value(tr, "D_VOL"))
      s.inst[i].mute = reaper.GetMediaTrackInfo_Value(tr, "B_MUTE") > 0
      found = found + 1
    end
  end
  if found == 0 then
    status_text = "No instrument tracks are assigned, so nothing was captured."
    return
  end
  s.stored = true
  save_state()
  status_text = string.format("Captured the mixer into \"%s\".", s.name)
end

local function edit_inst(inst_index, mute, vol)
  local s = snapshots[selected]
  local inst = s.inst[inst_index]
  if mute ~= nil then inst.mute = mute end
  if vol ~= nil then inst.vol = safe_vol(vol) end
  s.stored = true
  save_state()
  if hear_edits then apply_inst(inst_index, inst) end
end

local function set_all_mute(mute)
  local s = snapshots[selected]
  for i = 1, 4 do
    s.inst[i].mute = mute
  end
  s.stored = true
  save_state()
  if hear_edits then apply_snapshot(selected) end
end

local function clear_snapshot(index)
  local prev = snapshots[index]
  local fresh = default_snapshot(index)
  fresh.name = prev.name
  fresh.cc = prev.cc
  fresh.ch = prev.ch
  snapshots[index] = fresh
  if last_recalled == index then last_recalled = nil end
  save_state()
  status_text = string.format("Cleared the mix in \"%s\". The mixer was not changed.", fresh.name)
end

local function channel_matches(snap_ch, msg_ch)
  return snap_ch == 0 or snap_ch == msg_ch
end

local function find_cc_target(ch, cc)
  local match, conflict
  for i, s in ipairs(snapshots) do
    if s.cc == cc and channel_matches(s.ch, ch) then
      if not match then
        match = i
      else
        conflict = true
        break
      end
    end
  end
  return match, conflict
end

local function cc_in_use(index)
  local s = snapshots[index]
  if not s or s.cc < 0 then return nil end
  for i, other in ipairs(snapshots) do
    if i ~= index and other.cc == s.cc then
      if s.ch == 0 or other.ch == 0 or s.ch == other.ch then
        return i
      end
    end
  end
  return nil
end

local function handle_cc(ch, cc, val, ts)
  local key = ch * 128 + cc
  local prev = cc_memory[key]
  cc_memory[key] = { val = val, ts = ts }

  if learn_index and snapshots[learn_index] then
    local s = snapshots[learn_index]
    s.cc = cc
    learn_index = nil
    save_state()
    last_midi_text = string.format("MIDI ch %d   CC %d   value %d    learned", ch, cc, val)
    status_text = string.format("\"%s\" recalls on CC %d. Press that button again to test it.", s.name, cc)
    return
  end

  local rising = val >= CC_THRESHOLD and (not prev or prev.val < CC_THRESHOLD)
  -- A second identical high value after a gap is a button that only sends 127.
  -- A knob changes the value as it moves, so it does not take this path.
  local again = false
  if not rising and prev and val >= CC_THRESHOLD and val == prev.val then
    again = (ts - prev.ts) >= CC_RETRIGGER_GAP
  end

  if reaper.time_precise() < arm_at then
    last_midi_text = string.format("MIDI ch %d   CC %d   value %d", ch, cc, val)
    return
  end

  if not rising and not again then
    last_midi_text = string.format("MIDI ch %d   CC %d   value %d", ch, cc, val)
    return
  end

  local match, conflict = find_cc_target(ch, cc)
  if not match then
    last_midi_text = string.format("MIDI ch %d   CC %d   value %d    no snapshot on this CC", ch, cc, val)
    return
  end

  local s = snapshots[match]
  if not s.stored then
    last_midi_text = string.format("MIDI ch %d   CC %d   value %d    \"%s\" is empty", ch, cc, val, s.name)
    status_text = string.format("\"%s\" is on CC %d, but it has no mix yet.", s.name, cc)
    return
  end

  recall(match)
  local note = conflict and "    another snapshot uses this CC too; the first one won" or ""
  last_midi_text = string.format("MIDI ch %d   CC %d   value %d    recalled \"%s\"%s", ch, cc, val, s.name, note)
end

local function handle_midi(buf, ts)
  if not buf or #buf < 3 then return end
  local status, num, val = buf:byte(1, 3)
  if not status or not num or not val then return end
  if (status & 0xF0) ~= 0xB0 then return end
  handle_cc((status & 0x0F) + 1, num, val, ts)
end

local function poll_midi()
  local pending = {}
  local i = 0
  while i < 32 do
    local retval, buf, ts = reaper.MIDI_GetRecentInputEvent(i)
    if not retval or retval == 0 or not ts or ts <= last_midi_ts then break end
    pending[#pending + 1] = { buf = buf, ts = ts }
    i = i + 1
  end
  if #pending == 0 then return end
  last_midi_ts = pending[1].ts
  for n = #pending, 1, -1 do
    handle_midi(pending[n].buf, pending[n].ts)
  end
end

local function mix_summary(s)
  if not s.stored then return "empty" end
  local parts = {}
  for i = 1, 4 do
    parts[i] = s.inst[i].mute and "-" or SLOT_SHORT[i]
  end
  return table.concat(parts, " ")
end

local function correlated_sum_db(s)
  local sum, any = 0, false
  for i = 1, 4 do
    if not s.inst[i].mute then
      any = true
      sum = sum + safe_vol(s.inst[i].vol)
    end
  end
  if not any or sum <= 0 then return nil end
  return vol_to_db(sum)
end

local function push_recall_colors()
  reaper.ImGui_PushStyleColor(ctx, COL_BUTTON, 0x2E7D32FF)
  reaper.ImGui_PushStyleColor(ctx, COL_BUTTON_HOVER, 0x388E3CFF)
  reaper.ImGui_PushStyleColor(ctx, COL_BUTTON_ACTIVE, 0x1B5E20FF)
end

local function draw_track_combo(i)
  local tr = resolve_track(i)
  local preview = tr and track_caption(tr) or "(none)"
  reaper.ImGui_PushID(ctx, i)
  reaper.ImGui_SetNextItemWidth(ctx, 280)
  if reaper.ImGui_BeginCombo(ctx, "##track", preview) then
    if reaper.ImGui_Selectable(ctx, "(none)", track_guids[i] == "") then
      track_guids[i] = ""
      save_state()
    end
    local count = reaper.CountTracks(0)
    for n = 0, count - 1 do
      local candidate = reaper.GetTrack(0, n)
      local guid = reaper.GetTrackGUID(candidate)
      reaper.ImGui_PushID(ctx, n)
      if reaper.ImGui_Selectable(ctx, track_caption(candidate), guid == track_guids[i]) then
        track_guids[i] = guid
        save_state()
      end
      reaper.ImGui_PopID(ctx)
    end
    reaper.ImGui_EndCombo(ctx)
  end
  reaper.ImGui_PopID(ctx)
end

local function draw_track_pickers()
  for i = 1, 4 do
    reaper.ImGui_AlignTextToFramePadding(ctx)
    reaper.ImGui_Text(ctx, SLOT_LABELS[i])
    reaper.ImGui_SameLine(ctx, 70)
    draw_track_combo(i)
    if track_guids[i] ~= "" and not resolve_track(i) then
      reaper.ImGui_SameLine(ctx)
      reaper.ImGui_TextColored(ctx, 0xFF6666FF, "missing in this project")
    end
  end

  if reaper.ImGui_Button(ctx, "Find organ / piano / keys / synth") then
    local missing = autodetect()
    save_state()
    if #missing == 0 then
      status_text = "Assigned organ, piano, keys, and synth."
    else
      status_text = "Could not find: " .. table.concat(missing, ", ")
    end
  end
  reaper.ImGui_SameLine(ctx)
  local last_cc = FIRST_CC + SNAPSHOT_COUNT - 1
  if reaper.ImGui_Button(ctx, string.format("Assign CC %d-%d", FIRST_CC, last_cc)) then
    for i = 1, SNAPSHOT_COUNT do
      snapshots[i].cc = (FIRST_CC + i - 1) % 128
    end
    save_state()
    status_text = string.format("Snapshot 1 is CC %d, snapshot %d is CC %d.", FIRST_CC, SNAPSHOT_COUNT, (FIRST_CC + SNAPSHOT_COUNT - 1) % 128)
  end
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, "Clear CCs") then
    for i = 1, SNAPSHOT_COUNT do
      snapshots[i].cc = -1
    end
    save_state()
    status_text = "Cleared every snapshot CC."
  end
  reaper.ImGui_SameLine(ctx)
  local hear_changed, hear = reaper.ImGui_Checkbox(ctx, "Hear edits", hear_edits)
  if hear_changed then hear_edits = hear end
end

local function draw_snapshot_list()
  local flags = TABLE_FLAGS
  if reaper.ImGui_BeginTable(ctx, "snapshots", 4, flags) then
    reaper.ImGui_TableSetupColumn(ctx, "#", reaper.ImGui_TableColumnFlags_WidthFixed(), 36)
    reaper.ImGui_TableSetupColumn(ctx, "Name", reaper.ImGui_TableColumnFlags_WidthStretch())
    reaper.ImGui_TableSetupColumn(ctx, "Mix", reaper.ImGui_TableColumnFlags_WidthFixed(), 118)
    reaper.ImGui_TableSetupColumn(ctx, "CC", reaper.ImGui_TableColumnFlags_WidthFixed(), 64)
    for i, s in ipairs(snapshots) do
      reaper.ImGui_TableNextRow(ctx)
      reaper.ImGui_TableNextColumn(ctx)
      reaper.ImGui_PushID(ctx, i)
      local mark = (i == last_recalled) and (tostring(i) .. " *") or tostring(i)
      if reaper.ImGui_Selectable(ctx, mark, selected == i, SPAN_FLAGS) then
        selected = i
      end
      if reaper.ImGui_IsItemHovered(ctx) and reaper.ImGui_IsMouseDoubleClicked(ctx, 0) then
        recall(i)
      end
      reaper.ImGui_TableNextColumn(ctx)
      reaper.ImGui_Text(ctx, s.name ~= "" and s.name or ("Snapshot " .. i))
      reaper.ImGui_TableNextColumn(ctx)
      if s.stored then
        reaper.ImGui_Text(ctx, mix_summary(s))
      else
        reaper.ImGui_TextDisabled(ctx, "empty")
      end
      reaper.ImGui_TableNextColumn(ctx)
      if s.cc < 0 then
        reaper.ImGui_TextDisabled(ctx, "-")
      elseif cc_in_use(i) then
        reaper.ImGui_TextColored(ctx, 0xFFCC66FF, "CC " .. s.cc)
      else
        reaper.ImGui_Text(ctx, "CC " .. s.cc)
      end
      reaper.ImGui_PopID(ctx)
    end
    reaper.ImGui_EndTable(ctx)
  end
  reaper.ImGui_TextDisabled(ctx, "* is the last snapshot recalled. Double-click a row to recall it.")
  reaper.ImGui_TextDisabled(ctx, "Mix order is Organ, Piano, Keys, Synth. A dash is muted.")
end

local function draw_inst_row(s, i)
  local inst = s.inst[i]
  reaper.ImGui_PushID(ctx, i)
  local changed, on = reaper.ImGui_Checkbox(ctx, "##on", not inst.mute)
  if changed then edit_inst(i, not on, nil) end
  reaper.ImGui_SameLine(ctx)
  reaper.ImGui_AlignTextToFramePadding(ctx)
  local caption = slot_caption(i)
  if #caption > 18 then caption = caption:sub(1, 16) .. "..." end
  if inst.mute then
    reaper.ImGui_TextDisabled(ctx, caption)
  else
    reaper.ImGui_Text(ctx, caption)
  end
  reaper.ImGui_SameLine(ctx, 210)
  local db = vol_to_db(inst.vol)
  local shown = math.max(-60, math.min(12, db))
  reaper.ImGui_SetNextItemWidth(ctx, 190)
  local db_changed, new_db = reaper.ImGui_SliderDouble(ctx, "##db", shown, -60, 12, "%.1f dB")
  local dragging = reaper.ImGui_IsItemActive(ctx) or reaper.ImGui_IsItemDeactivatedAfterEdit(ctx)
  if db_changed and dragging then
    edit_inst(i, nil, db_to_vol(new_db))
  end
  reaper.ImGui_SameLine(ctx)
  local pct = safe_vol(inst.vol) * 100
  reaper.ImGui_SetNextItemWidth(ctx, 64)
  local pct_changed, new_pct = reaper.ImGui_InputDouble(ctx, "##pct", pct, 0, 0, "%.0f")
  if pct_changed then
    new_pct = math.max(0, math.min(400, new_pct))
    edit_inst(i, nil, new_pct / 100)
  end
  reaper.ImGui_SameLine(ctx)
  reaper.ImGui_Text(ctx, "%")
  reaper.ImGui_PopID(ctx)
end

local function draw_editor()
  local s = snapshots[selected]
  if not s then return end

  reaper.ImGui_Text(ctx, "Snapshot " .. selected)
  reaper.ImGui_SetNextItemWidth(ctx, -1)
  local name_changed, name = reaper.ImGui_InputText(ctx, "Name", s.name)
  if name_changed then
    s.name = name:gsub("[\t\r\n]", " "):sub(1, 64)
    save_state()
  end

  reaper.ImGui_SetNextItemWidth(ctx, 90)
  local cc_changed, cc = reaper.ImGui_InputInt(ctx, "CC", s.cc)
  if cc_changed then
    s.cc = math.max(-1, math.min(127, cc))
    save_state()
  end
  reaper.ImGui_SameLine(ctx)
  local ch_preview = s.ch == 0 and "Any channel" or ("Channel " .. s.ch)
  reaper.ImGui_SetNextItemWidth(ctx, 130)
  if reaper.ImGui_BeginCombo(ctx, "##channel", ch_preview) then
    if reaper.ImGui_Selectable(ctx, "Any channel", s.ch == 0) then
      s.ch = 0
      save_state()
    end
    for ch = 1, 16 do
      if reaper.ImGui_Selectable(ctx, "Channel " .. ch, s.ch == ch) then
        s.ch = ch
        save_state()
      end
    end
    reaper.ImGui_EndCombo(ctx)
  end
  reaper.ImGui_SameLine(ctx)
  local learning = learn_index == selected
  if learning then
    reaper.ImGui_PushStyleColor(ctx, COL_BUTTON, 0xAA4400FF)
    reaper.ImGui_PushStyleColor(ctx, COL_BUTTON_HOVER, 0xCC5500FF)
    reaper.ImGui_PushStyleColor(ctx, COL_BUTTON_ACTIVE, 0x882200FF)
  end
  local learn_label = learning and "Listening..." or "Learn CC"
  if reaper.ImGui_Button(ctx, learn_label) then
    if learning then
      learn_index = nil
      status_text = "MIDI learn cancelled."
    else
      learn_index = selected
      status_text = "Press the controller button for this snapshot."
    end
  end
  if learning then reaper.ImGui_PopStyleColor(ctx, 3) end

  reaper.ImGui_TextDisabled(ctx, "CC -1 means this snapshot has no button. A press is a value of 64 or higher.")
  local other = cc_in_use(selected)
  if other then
    reaper.ImGui_TextColored(ctx, 0xFFCC66FF, string.format("CC %d is also on \"%s\". The lower snapshot number wins.", s.cc, snapshots[other].name))
  end

  reaper.ImGui_Spacing(ctx)
  if reaper.ImGui_Button(ctx, "Capture mixer") then capture(selected) end
  reaper.ImGui_SameLine(ctx)
  if s.stored then
    push_recall_colors()
    if reaper.ImGui_Button(ctx, "Recall", 110, 0) then recall(selected) end
    reaper.ImGui_PopStyleColor(ctx, 3)
  else
    reaper.ImGui_BeginDisabled(ctx)
    reaper.ImGui_Button(ctx, "Recall", 110, 0)
    reaper.ImGui_EndDisabled(ctx)
  end
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, "Clear mix") then clear_snapshot(selected) end

  reaper.ImGui_Separator(ctx)
  if reaper.ImGui_Button(ctx, "All on") then set_all_mute(false) end
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_Button(ctx, "All off") then set_all_mute(true) end
  reaper.ImGui_TextDisabled(ctx, "Checked means that instrument is heard. 100% is 0 dB.")

  for i = 1, 4 do
    draw_inst_row(s, i)
  end

  reaper.ImGui_Spacing(ctx)
  if not s.stored then
    reaper.ImGui_TextDisabled(ctx, "Empty slot. Set the mixer and capture it, or turn instruments on here.")
  else
    local sum_db = correlated_sum_db(s)
    if not sum_db then
      reaper.ImGui_TextDisabled(ctx, "All four instruments are muted in this snapshot.")
    else
      local msg = string.format("Rough level into - Keys, before the bus fader: %.1f dB.", sum_db)
      if sum_db > 6 then
        reaper.ImGui_TextColored(ctx, 0xFF8888FF, msg .. " Pull faders down if the bus clips.")
      elseif sum_db > 0 then
        reaper.ImGui_TextColored(ctx, 0xFFCC66FF, msg .. " Watch the bus meter.")
      else
        reaper.ImGui_TextWrapped(ctx, msg .. " Overlapping notes add up, so keep an eye on the bus meter.")
      end
    end
  end

  if hear_edits then
    reaper.ImGui_TextColored(ctx, 0xFFCC66FF, "Hear edits is on, so these faders move the real mixer.")
  end
end

local function draw_help()
  if not reaper.ImGui_CollapsingHeader(ctx, "Setup notes") then return end
  reaper.ImGui_TextWrapped(ctx,
    "Each snapshot stores the mute and the track fader of the four instruments. " ..
    "Recall does not move the - Keys fader. With REAPER's default post-fader sends, " ..
    "the instrument faders are the mix hitting that bus. Set them so the bus meter stays out of the red.\n\n" ..
    "Leave this window open while playing. Closing it stops MIDI recall. Dock the window if you want it out of the way.\n\n" ..
    "MIDI comes from hardware inputs enabled in Preferences > Audio > MIDI Devices. " ..
    "No track has to be record-armed. Use a button that sends the CC at 127 on press and 0 on release. " ..
    "Learn CC listens for the next CC and assigns its number to the selected snapshot.\n\n" ..
    "Turning an instrument off releases its notes and mutes its sends, so a key you already let go of cannot keep ringing. " ..
    "Empty snapshots never recall, so an unused button will not mute the rig. " ..
    "100% is 0 dB. 60% is about -4.4 dB, 40% is about -8 dB. Ctrl+click a fader to type a dB value.\n\n" ..
    "To keep more than 10 snapshots, raise SNAPSHOT_COUNT at the top of this script.")
end

local function draw_ui()
  draw_track_pickers()
  reaper.ImGui_Separator(ctx)
  if last_midi_text ~= "" then
    reaper.ImGui_Text(ctx, last_midi_text)
  else
    reaper.ImGui_TextDisabled(ctx, "Waiting for MIDI. Enable the controller under Preferences > Audio > MIDI Devices.")
  end
  if status_text ~= "" then
    reaper.ImGui_TextDisabled(ctx, status_text)
  end

  local avail_w, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
  local list_w = math.min(420, math.max(280, avail_w * 0.46))
  local body_h = math.max(80, avail_h - 4)
  -- BeginChild already calls EndChild when it returns false (the panel is
  -- clipped). Calling EndChild again closes the main window instead.
  if reaper.ImGui_BeginChild(ctx, "list", list_w, body_h, CHILD_FLAGS) then
    draw_snapshot_list()
    reaper.ImGui_EndChild(ctx)
  end
  reaper.ImGui_SameLine(ctx)
  if reaper.ImGui_BeginChild(ctx, "editor", 0, body_h, CHILD_FLAGS) then
    draw_editor()
    reaper.ImGui_Spacing(ctx)
    draw_help()
    reaper.ImGui_EndChild(ctx)
  end
end

local function release_ui()
  -- Current ReaImGui frees the context when the script stops deferring.
  -- DestroyContext is not part of that API, so calling it fails on close.
  if ctx and reaper.ImGui_DestroyContext then
    reaper.ImGui_DestroyContext(ctx)
  end
  ctx = nil
end

local function clear_token()
  if token and reaper.GetExtState(EXT, TOKEN_KEY) == token then
    reaper.SetExtState(EXT, TOKEN_KEY, "", false)
  end
end

local function shutdown()
  release_ui()
  clear_token()
end

local function ensure_project()
  local proj = reaper.EnumProjects(-1)
  if proj ~= loaded_proj then
    load_state()
  end
end

local function loop()
  if reaper.GetExtState(EXT, TOKEN_KEY) ~= token then
    release_ui()
    return
  end

  ensure_project()
  poll_midi()

  reaper.ImGui_SetNextWindowSize(ctx, 980, 660, reaper.ImGui_Cond_FirstUseEver())
  reaper.ImGui_SetNextWindowSizeConstraints(ctx, 760, 480, 2400, 1600)

  local visible, open = reaper.ImGui_Begin(ctx, "Keys Snapshots - Jamper Pipols", true)
  if visible then
    draw_ui()
    reaper.ImGui_End(ctx)
  end

  if open then
    reaper.defer(loop)
  else
    shutdown()
  end
end

-- ReaImGui 0.10 renamed ChildFlags_Border to ChildFlags_Borders, so a raw
-- APIExists check for the old name fails even when the binding is installed.
-- Loading API 0.9.3 turns the compatibility shim back on.
if not reaper.ImGui_GetBuiltinPath then
  reaper.ShowMessageBox(
    "ReaImGui is not loaded.\n\nInstall \"ReaImGui: ReaScript binding for Dear ImGui\" from ReaPack. The markdown and documentation packages are only docs, and they are not required.\n\nRestart REAPER after installing the binding, then run this script again.",
    "Keys Snapshots",
    0
  )
  return
end

package.path = reaper.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path
local imgui_ok, imgui_err = pcall(function()
  require('imgui')('0.9.3')
end)
if not imgui_ok then
  reaper.ShowMessageBox(
    "ReaImGui is installed, but this script could not enable API 0.9.3.\n\n" .. tostring(imgui_err),
    "Keys Snapshots",
    0
  )
  return
end

TABLE_FLAGS = reaper.ImGui_TableFlags_RowBg()
CHILD_FLAGS = reaper.ImGui_ChildFlags_Border()
SPAN_FLAGS = reaper.ImGui_SelectableFlags_SpanAllColumns and reaper.ImGui_SelectableFlags_SpanAllColumns() or 0
COL_BUTTON = reaper.ImGui_Col_Button()
COL_BUTTON_HOVER = reaper.ImGui_Col_ButtonHovered()
COL_BUTTON_ACTIVE = reaper.ImGui_Col_ButtonActive()

token = string.format("%.6f", reaper.time_precise())
reaper.SetExtState(EXT, TOKEN_KEY, token, false)
-- ReaImGui frees the context when the script ends. Destroying it again from
-- atexit can crash, so this only releases the single-instance token.
reaper.atexit(clear_token)

ctx = reaper.ImGui_CreateContext("Keys Snapshots")
load_state()
reaper.defer(loop)
