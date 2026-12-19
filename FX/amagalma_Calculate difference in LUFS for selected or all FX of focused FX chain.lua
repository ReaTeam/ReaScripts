-- @description Calculate difference in LUFS for selected or all FX of focused FX chain
-- @author amagalma
-- @version 3.00
-- @changelog
--   - Only the selected FX are compared. FX after the last selected FX (root level of the chain) are bypassed in both measurements, in order to speed things up
--   - FX states are always restored, even if an error occurs
--   - Fixed various bugs in edge cases
--   - Improved Report
--   - Selected bypassed FX are enabled for the measurement (and flagged in the report); when no FX is selected, bypassed FX are skipped
--   - Offline FX are skipped; if no measurable FX remain, nothing is measured
--   - Track FX: stops with a message if the track's FX chain is disabled
--   - Stops with a message if the track or item is muted, or if a container holding the FX is bypassed, offline or has its wet at 0%
--   - FX with their wet at exactly 0% are skipped
--   - v3 improved with the help of Claude AI
-- @donation https://www.paypal.me/amagalma
-- @about
--   # Calculates the volume difference that the selected FX (or all the FX, if none is selected) will bring, using dry runs (no files are created). The opposite value of the level difference is copied to the clipboard.
--
--   - The correct dry run action will be smartly chosen
--   - Time Selection is taken into account
--   - An FX chain must be visible
--   - FX placed after the last selected FX are bypassed in both measurements (not inside containers)
--   - Shows detailed report
--   - JS_ReaScriptAPI and SWS Extensions are required

local format = string.format

-- FUNCTIONS --------------------------------

local function msg(text)
  reaper.MB(text, "Calculate LUFS difference of FX", 0)
end

local function round(num, numDecimalPlaces)
  local mult = 10^(numDecimalPlaces or 0)
  if num >= 0 then return math.floor(num * mult + 0.5) / mult
  else return math.ceil(num * mult - 0.5) / mult end
end

local function CheckDependencies()
  local missing = {}
  if not reaper.APIExists("JS_Window_FindEx") then
    missing[#missing+1] = "JS_ReaScriptAPI"
  end
  if not reaper.APIExists("CF_GetTakeFXChain") then
    missing[#missing+1] = "SWS Extension"
  end
  if #missing > 0 then
    msg("Please install the following (e.g. via ReaPack):\n\n" .. table.concat(missing, "\n"))
    return false
  end
  return true
end

-- Take or track FX functions, chosen once
local function GetFXAPI(is_take)
  if is_take then
    return {
      GetCount = reaper.TakeFX_GetCount,
      GetEnabled = reaper.TakeFX_GetEnabled,
      SetEnabled = reaper.TakeFX_SetEnabled,
      GetFXName = reaper.TakeFX_GetFXName,
      GetOffline = reaper.TakeFX_GetOffline,
      GetParam = reaper.TakeFX_GetParam,
      GetParamFromIdent = reaper.TakeFX_GetParamFromIdent,
      GetNamedConfigParm = reaper.TakeFX_GetNamedConfigParm,
    }
  end
  return {
    GetCount = reaper.TrackFX_GetCount,
    GetEnabled = reaper.TrackFX_GetEnabled,
    SetEnabled = reaper.TrackFX_SetEnabled,
    GetFXName = reaper.TrackFX_GetFXName,
    GetOffline = reaper.TrackFX_GetOffline,
    GetParam = reaper.TrackFX_GetParam,
    GetParamFromIdent = reaper.TrackFX_GetParamFromIdent,
    GetNamedConfigParm = reaper.TrackFX_GetNamedConfigParm,
  }
end

-- true if the FX (or container) has a wet parameter that is exactly 0% (it then does nothing)
local function IsFullyDry(api, obj, id)
  local p = api.GetParamFromIdent(obj, id, ":wet")
  if not p or p < 0 then return false end
  return (api.GetParam(obj, id, p)) == 0
end

-- modified Justin's function
-- returns a list of 1-based IDs (with field .depth), or nil if the address is bad
local function get_container_path_from_fx_id(api, ptr, fxidx)
  if (fxidx & 0x2000000) ~= 0 then
    local ret, ret_n = {}, 0
    local n = api.GetCount(ptr)
    local curidx = (fxidx - 0x2000000) % (n + 1)
    local remain = math.floor((fxidx - 0x2000000) / (n + 1))
    if curidx < 1 then return nil end -- bad address
    local addr, addr_sc = curidx + 0x2000000, n + 1
    while true do
      local ccok, cc = api.GetNamedConfigParm(ptr, addr, "container_count")
      if not ccok then return nil end -- not a container
      ret_n = ret_n + 1
      ret[ret_n] = curidx
      n = tonumber(cc)
      if remain <= n then
        if remain > 0 then
          ret_n = ret_n + 1
          ret[ret_n] = remain
        end
        ret.depth = ret_n
        return ret
      end
      curidx = remain % (n + 1)
      remain = math.floor(remain / (n + 1))
      if curidx < 1 then return nil end -- bad address
      addr = addr + addr_sc * curidx
      addr_sc = addr_sc * (n + 1)
    end
  end
  return { fxidx + 1, depth = 1 }
end

-- returns a fx-address from a list of 1-based IDs
local function get_fx_id_from_container_path(api, ptr, idx1, ...)
  local sc, rv = api.GetCount(ptr) + 1, 0x2000000 + idx1
  for _, v in ipairs({...}) do
    local ccok, cc = api.GetNamedConfigParm(ptr, rv, "container_count")
    if ccok ~= true then return nil end
    rv = rv + sc * v
    sc = sc * (1 + tonumber(cc))
  end
  return rv
end

-- path: result of get_container_path_from_fx_id (its last ID is replaced by idx1)
local function get_fx_address(api, ptr, path, idx1)
  local depth = path.depth
  if depth == 1 then return idx1 - 1 end -- root level: plain 0-based index
  local ids = {}
  for i = 1, depth - 1 do ids[i] = path[i] end
  ids[depth] = idx1
  return get_fx_id_from_container_path(api, ptr, table.unpack(ids))
end

local function getFXListHWND(FXChain_hwnd, CurrentFXDepth)
  local hwnd = FXChain_hwnd
  for _ = 2, CurrentFXDepth do
    hwnd = reaper.JS_Window_FindEx(hwnd, hwnd, "#32770", "")
    if not hwnd then return nil end
  end
  return reaper.JS_Window_FindChildByID(hwnd, 1076)
end

-- returns 0-based indices of the selected FX (all FX if none is selected)
-- and true if the FX were selected explicitly, false if it fell back to "all FX"
local function GetSelectedFX(FXList_hwnd)
  local sel_FX = {}
  local explicit = false
  local count, items = reaper.JS_ListView_ListAllSelItems(FXList_hwnd)
  if count and count > 0 then
    explicit = true
    for i in items:gmatch("%d+") do
      sel_FX[#sel_FX+1] = tonumber(i)
    end
    table.sort(sel_FX)
  else
    for i = 0, reaper.JS_ListView_GetItemCount(FXList_hwnd) - 1 do
      sel_FX[#sel_FX+1] = i
    end
  end
  return sel_FX, explicit
end

-- returns the dry run action id, or nil if the user cancelled
local function ChooseDryAction(is_take, is_master)
  if is_take then
    return 42437 -- Calculate loudness of selected items, including take and track FX and settings
  elseif is_master then
    return 42441 -- Calculate loudness of master mix within time selection
  end
  local choice = gfx.showmenu("#How many track channels to use?||Stereo only (use when sidechaining)|All channels (stereo/multichannel)")
  if choice == 0 then return nil end
  return choice == 2 and 43811 or 42439 -- Calculate loudness of selected tracks within time selection
end

-- Selects only the item/track that owns the FX. Returns a function that restores the selection
local function SelectOnlyOwner(take, item, track)
  if take then
    local was_selected = reaper.GetMediaItemInfo_Value(item, "B_UISEL") > 0
    local saved = {}
    for i = reaper.CountSelectedMediaItems(0) - 1, 0, -1 do
      local it = reaper.GetSelectedMediaItem(0, i)
      saved[#saved+1] = it
      reaper.SetMediaItemSelected(it, false)
    end
    reaper.SetMediaItemSelected(item, true)
    return function()
      reaper.SetMediaItemSelected(item, false)
      for i = 1, #saved do reaper.SetMediaItemSelected(saved[i], true) end
      if was_selected then reaper.SetMediaItemSelected(item, true) end
    end
  else
    local was_selected = reaper.GetMediaTrackInfo_Value(track, "I_SELECTED") > 0
    local saved = {}
    for i = reaper.CountSelectedTracks(0) - 1, 0, -1 do
      local tr = reaper.GetSelectedTrack(0, i)
      saved[#saved+1] = tr
      reaper.SetTrackSelected(tr, false)
    end
    reaper.SetTrackSelected(track, true)
    return function()
      reaper.SetTrackSelected(track, false)
      for i = 1, #saved do reaper.SetTrackSelected(saved[i], true) end
      if was_selected then reaper.SetTrackSelected(track, true) end
    end
  end
end

local function ParseStats(str)
  local t = {}
  for k, v in str:gmatch("(%w+):([^;]*)") do
    if k ~= "FILE" then
      local n = tonumber(v)
      if n then t[k] = n end
    end
  end
  if not t.CLIP then t.CLIP = 0 end
  return t
end

local PRIORITY = { LUFSI = 1, LUFSS = 2, LUFSM = 3, LRA = 4 }

-- Builds the text block that says what was measured: track, take and FX names
local function DescribeMeasurement(api, obj, track, is_master, take, targets, after, in_container, was_bypassed, skipped)
  local lines = {}

  if is_master then
    lines[#lines+1] = "Track: MASTER"
  else
    local num = math.floor(reaper.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER"))
    local _, name = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
    lines[#lines+1] = format("Track: %d%s", num, name ~= "" and (' - "' .. name .. '"') or " (unnamed)")
  end
  if take then
    local _, tname = reaper.GetSetMediaItemTakeInfo_String(take, "P_NAME", "", false)
    lines[#lines+1] = format("Take:  %s", tname ~= "" and ('"' .. tname .. '"') or "(unnamed)")
  end

  local function fxName(id)
    local _, n = api.GetFXName(obj, id)
    return (n and n ~= "") and n or "(unnamed FX)"
  end

  local function names(ids, indent)
    local t = {}
    for i, id in ipairs(ids) do
      local flag = was_bypassed[id] and " (was bypassed, enabled for measurement)" or ""
      t[#t+1] = format("%s%d. %s%s", indent, i, fxName(id), flag)
    end
    return t
  end

  lines[#lines+1] = format("Measured FX (%d):", #targets)
  for _, l in ipairs(names(targets, "  ")) do lines[#lines+1] = l end

  if #skipped > 0 then
    lines[#lines+1] = format("Skipped FX (%d):", #skipped)
    for i, s in ipairs(skipped) do
      lines[#lines+1] = format("  %d. %s (skipped, %s)", i, fxName(s.id), s.reason)
    end
  end

  if #after > 0 then
    lines[#lines+1] = format("Bypassed in both measurements, after the last measured FX (%d):", #after)
    for _, l in ipairs(names(after, "  ")) do lines[#lines+1] = l end
  elseif in_container then
    lines[#lines+1] = "(Bypassing FX after the measured ones is not applied inside containers)"
  end

  return table.concat(lines, "\n")
end

local function Report(dryAction, with_stats, without_stats, info)
  local w, wo = ParseStats(with_stats), ParseStats(without_stats)

  local keys = {}
  for k in pairs(w) do
    if wo[k] then keys[#keys+1] = k end
  end
  table.sort(keys, function(a, b)
    local pa, pb = PRIORITY[a] or 100, PRIORITY[b] or 100
    if pa ~= pb then return pa < pb end
    return a < b
  end)

  local function fmt(k, v)
    if k == "CLIP" then return format("%d", math.floor(v + 0.5)) end
    return format("%.2f", v)
  end

  -- build the rows first, then size the columns from the longest entries
  local rows, LUFSdif = {}, nil
  local wLabel, wWithout, wWith = 0, #"without", #"with FX"
  for _, k in ipairs(keys) do
    local dif = w[k] - wo[k]
    local row = {
      label = k .. ":",
      without = fmt(k, wo[k]),
      with = fmt(k, w[k]),
      dif = dif == 0 and "(no difference)" or format("(dif: %s)", fmt(k, dif)),
    }
    rows[#rows+1] = row
    wLabel = math.max(wLabel, #row.label)
    wWithout = math.max(wWithout, #row.without)
    wWith = math.max(wWith, #row.with)
    if k == "LUFSI" then LUFSdif = round(dif, 2) end
  end

  local rowFmt = format("%%-%ds  %%%ds  ===>  %%%ds   %%s", wLabel, wWithout, wWith)
  local lines = {}
  for i, row in ipairs(rows) do
    lines[i] = format(rowFmt, row.label, row.without, row.with, row.dif)
  end

  local title = format("Action used: '%s'",
    (reaper.CF_GetCommandText(0, dryAction):gsub(",?%s?via dry run render", "")))
  local out = { "\n", title, "\n", string.rep("-", #title), "\n", info, "\n\n" }
  out[#out+1] = format(rowFmt, "", "without", "with FX", "") .. "\n"
  out[#out+1] = table.concat(lines, "\n")
  out[#out+1] = "\n\n"

  if LUFSdif then
    if LUFSdif == 0 then LUFSdif = 0 end -- avoid "-0"
    reaper.CF_SetClipboard(format("%.2f", -LUFSdif))
    out[#out+1] = format("Difference in LUFS-I is %.2f dB (opposite value copied to clipboard)\n\n", LUFSdif)
  else
    out[#out+1] = "LUFS-I could not be measured (nothing to measure, or silence?). Nothing was copied to the clipboard.\n\n"
  end

  reaper.ClearConsole()
  reaper.ShowConsoleMsg(table.concat(out))
end

-- MAIN --------------------------------------------------------------------

local function main()
  if not CheckDependencies() then return end

  local retval, track_idx, item_idx, take_idx, fx = reaper.GetTouchedOrFocusedFX(1)
  if not retval then
    msg("No focused FX chain found.\nOpen an FX chain and click on it first.")
    return
  end
  if (fx & 0x1000000) ~= 0 then
    msg("Input / record FX chains are not supported.")
    return
  end

  local track = track_idx ~= -1 and reaper.GetTrack(0, track_idx) or reaper.GetMasterTrack(0)
  local is_master = track_idx == -1
  local item = item_idx ~= -1 and reaper.GetMediaItem(0, item_idx) or nil
  local take = (item and take_idx ~= -1) and reaper.GetTake(item, take_idx) or nil
  if item_idx ~= -1 and not take then
    msg("Could not find the take of the focused FX chain.")
    return
  end
  if take and reaper.GetActiveTake(item) ~= take then
    msg("The focused FX chain belongs to a take that is not the active take of its item.\n" ..
        "Make it the active take and try again.")
    return
  end

  local obj = take or track
  local api = GetFXAPI(take ~= nil)

  -- A disabled track FX chain would make both measurements identical
  if not take and reaper.GetMediaTrackInfo_Value(track, "I_FXEN") == 0 then
    msg("The FX chain of this track is disabled.\n" ..
        "Enable it (turn off the chain's bypass) and try again.")
    return
  end

  -- A muted track or item renders silence
  if reaper.GetMediaTrackInfo_Value(track, "B_MUTE") > 0 then
    msg("The track is muted.\nUnmute it and try again.")
    return
  end
  if item and reaper.GetMediaItemInfo_Value(item, "B_MUTE") > 0 then
    msg("The item is muted.\nUnmute it and try again.")
    return
  end

  -- Locate the FX chain and the list of the FX in the current container level
  local FXChain_hwnd = take and reaper.CF_GetTakeFXChain(take) or reaper.CF_GetTrackFXChain(track)
  if not FXChain_hwnd then
    msg("The FX chain must be visible.")
    return
  end
  local path = get_container_path_from_fx_id(api, obj, fx)
  if not path then
    msg("Could not resolve the address of the focused FX.")
    return
  end
  -- If the FX are inside containers, none of the containers may be bypassed or offline
  for k = 1, path.depth - 1 do
    local cid = get_fx_id_from_container_path(api, obj, table.unpack(path, 1, k))
    if cid then
      local problem
      if api.GetOffline(obj, cid) then problem = "is offline"
      elseif not api.GetEnabled(obj, cid) then problem = "is bypassed"
      elseif IsFullyDry(api, obj, cid) then problem = "has its wet set to 0%" end
      if problem then
        local _, cname = api.GetFXName(obj, cid)
        msg(format("The container '%s' that holds the FX %s.\nFix it and try again.",
          (cname and cname ~= "") and cname or "(unnamed container)", problem))
        return
      end
    end
  end

  local FXList_hwnd = getFXListHWND(FXChain_hwnd, path.depth)
  if not FXList_hwnd then
    msg("Could not find the FX list of the FX chain window.")
    return
  end
  local sel_FX, explicit = GetSelectedFX(FXList_hwnd)
  if #sel_FX == 0 then
    msg("There are no FX to measure.")
    return
  end

  -- Selected FX: measurable ones become targets, the others are skipped (and left untouched)
  --  - offline FX are always skipped
  --  - bypassed FX are skipped only when falling back to "all FX"; when explicitly
  --    selected they are enabled for the measurement
  local targets, skipped, was_bypassed = {}, {}, {}
  local last_target_idx
  for i = 1, #sel_FX do
    local id = get_fx_address(api, obj, path, sel_FX[i] + 1)
    if not id then
      msg("Could not resolve the address of one of the selected FX.")
      return
    end
    local enabled = api.GetEnabled(obj, id)
    if api.GetOffline(obj, id) then
      skipped[#skipped+1] = { id = id, reason = "offline" }
    elseif IsFullyDry(api, obj, id) then
      skipped[#skipped+1] = { id = id, reason = "wet is 0%" }
    elseif not explicit and not enabled then
      skipped[#skipped+1] = { id = id, reason = "bypassed" }
    else
      targets[#targets+1] = id
      last_target_idx = sel_FX[i]
      if not enabled then was_bypassed[id] = true end
    end
  end
  if #targets == 0 then
    local lines = { "There are no measurable FX:" }
    for _, s in ipairs(skipped) do
      local _, n = api.GetFXName(obj, s.id)
      lines[#lines+1] = format("  %s (%s)", (n and n ~= "") and n or "(unnamed FX)", s.reason)
    end
    msg(table.concat(lines, "\n"))
    return
  end

  -- At root level only: the FX after the last measured one
  local after = {}
  if path.depth == 1 then
    local is_skipped = {}
    for _, s in ipairs(skipped) do is_skipped[s.id] = true end
    for id = last_target_idx + 1, api.GetCount(obj) - 1 do
      if not is_skipped[id] then after[#after+1] = id end
    end
  end

  local dryAction = ChooseDryAction(take ~= nil, is_master)
  if not dryAction then return end -- cancelled

  -- Remember the original states of everything we are going to touch
  local original = {}
  for _, id in ipairs(targets) do
    original[#original+1] = { id = id, enabled = api.GetEnabled(obj, id) }
  end
  for _, id in ipairs(after) do
    original[#original+1] = { id = id, enabled = api.GetEnabled(obj, id) }
  end

  local function SetPass(with_fx)
    for _, id in ipairs(targets) do api.SetEnabled(obj, id, with_fx) end
    for _, id in ipairs(after) do api.SetEnabled(obj, id, false) end
  end

  local function Measure()
    SetPass(true)
    local ok1, with_stats = reaper.GetSetProjectInfo_String(0, "RENDER_STATS", tostring(dryAction), false)
    if not ok1 then error("The dry run failed (with FX).") end
    SetPass(false)
    local ok2, without_stats = reaper.GetSetProjectInfo_String(0, "RENDER_STATS", tostring(dryAction), false)
    if not ok2 then error("The dry run failed (without FX).") end
    return with_stats, without_stats
  end

  reaper.PreventUIRefresh(1)
  local restoreSelection = SelectOnlyOwner(take, item, track)
  local ok, with_stats, without_stats = pcall(Measure)
  -- always restore, whatever happened
  for _, s in ipairs(original) do api.SetEnabled(obj, s.id, s.enabled) end
  restoreSelection()
  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()

  if not ok then
    msg("An error occurred (all FX states and selections have been restored):\n\n" .. tostring(with_stats))
    return
  end

  local info = DescribeMeasurement(api, obj, track, is_master, take, targets, after, path.depth > 1,
    was_bypassed, skipped)
  Report(dryAction, with_stats, without_stats, info)
end

main()
reaper.defer(function() end)
