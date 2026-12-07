-- @description FX Organizer
-- @author EliHill
-- @version 1.1.0
-- @link Github https://github.com/eliyahillel/reaper-fx-organizer
-- @about
--   # FX Organizer
--
--   A clean ReaImGui interface for managing REAPER's native `reaper-fxfolders.ini` (`[HiddenFX]` and custom folders) without cluttering plugin names with `#`.
--
--   ## Features
--
--   - **Hide / Show plugins:** Click any plugin's status dot or select multiple plugins (`Shift`/`Cmd`/`Ctrl`) and press `H` to batch-hide or unhide them.
--   - **Format deduplication:** Automatically hides duplicate formats while keeping your preferred priority (`CLAP > VST3 > VST2 > AU`).
--   - **Auto-categorization:** Sorts visible plugins into category folders (`EQ`, `Dynamics`, `Reverb`, `Delay`, `Modulation`, `Instruments`, etc.).
--   - **Project Toolboxes:** Create custom plugin sets (e.g. `Live Mix`, `Podcast`) and switch between them. The active Toolbox is remembered per `.RPP` project.
--   - **Quick FX adding:** Double-click any plugin in the list (or press `Enter`) to add it straight to the selected track(s).
--   - **Safe editing:** Full Undo (`Cmd/Ctrl+Z`) and automatic `.bak` backup of `reaper-fxfolders.ini` before saving.
--
--   ## Notes & Requirements
--
--   - Requires **REAPER 7+** and **ReaImGui** (if missing, the script prompts ReaPack to open the install page).
--   - After saving changes to `[HiddenFX]` or folders, click **Save & Restart** (or restart REAPER) so REAPER's native FX Browser reloads `reaper-fxfolders.ini`.
--
--   *(Built with AI assistance.)*

-- @description REAPER FX Organizer
-- @author Eliyah
-- @version 1.1.0
-- @about
--   Clean, modern ReaImGui interface to hide, deduplicate (CLAP > VST3 > VST2 > AU),
--   auto-categorize, manage native REAPER 7 FX folders, and switch between per-project
--   plugin Toolboxes.
-- @changelog
--   v1.1.0 - Ground-up pro UI redesign: custom vector status dots, vector favorite stars,
--            tinted ghost format pills, right-aligned sidebar counts, Tools dropdown,
--            contextual bulk bar, and improved plugin name parsing.
--   v1.0.0 - Initial release.

local function ensure_reaim_gui()
  if reaper.ImGui_GetBuiltinPath and reaper.ImGui_CreateContext then
    return true
  end

  if reaper.APIExists("ReaPack_BrowsePackages") then
    local ans = reaper.MB(
      "FX Organizer requires the ReaImGui extension.\n\nWould you like to open ReaPack now to install 'ReaImGui: ReaScript binding for Dear ImGui'?",
      "FX Organizer — Missing Dependency",
      4 -- Yes/No
    )
    if ans == 6 then -- Yes
      reaper.ReaPack_BrowsePackages("ReaImGui: ReaScript binding for Dear ImGui")
    end
  else
    reaper.MB(
      "FX Organizer requires ReaImGui (and ReaPack to install it).\n\nPlease install ReaPack from https://reapack.com first, then install ReaImGui.",
      "FX Organizer — Missing Dependency",
      0
    )
  end
  return false
end

if not ensure_reaim_gui() then return end

package.path = reaper.ImGui_GetBuiltinPath() .. "/?.lua"
local ImGui = require "imgui" "0.9"

local OS = reaper.GetOS()
local IS_MAC = OS:find("OSX") ~= nil or OS:find("macOS") ~= nil
local IS_WIN = OS:find("Win") ~= nil
local SEP = IS_WIN and "\\" or "/"

local RESOURCE_PATH = reaper.GetResourcePath()
local FXFOLDERS_PATH = RESOURCE_PATH .. SEP .. "reaper-fxfolders.ini"
local FXTAGS_PATH = RESOURCE_PATH .. SEP .. "reaper-fxtags.ini"
local TOOLBOXES_PATH = RESOURCE_PATH .. SEP .. "reaper-fxorganizer-toolboxes.ini"

local FORMAT_PRIORITY = {
  CLAP  = 1,
  VST3  = 2,
  VST2  = 3,
  AU    = 4,
  JSFX  = 5,
  LV2   = 6,
  OTHER = 9,
}

local FORMAT_TO_TYPE = {
  JSFX = 2,
  VST2 = 3,
  VST3 = 3,
  AU   = 5,
  LV2  = 6,
  CLAP = 7,
}

-- Pro Audio Dark Palette (Linear / Apple Pro Apps inspired, 0xRRGGBBAA)
local C = {
  bg_app        = 0x0E1014FF,
  bg_sidebar    = 0x111419FF,
  bg_surface    = 0x151920FF,
  bg_elevated   = 0x1C212BFF,
  bg_hover      = 0x232936FF,
  bg_active     = 0x2A3242FF,
  bg_selected   = 0x1E2F4DFF,
  border        = 0x232833FF,
  border_subtle = 0x1B1F28FF,
  hairline      = 0xFFFFFF0D,

  text_primary  = 0xECF0F7FF,
  text_secondary= 0x8F9BB0FF,
  text_muted    = 0x5B6475FF,
  text_hidden   = 0x4E5666FF,

  accent        = 0x4C82F7FF,
  accent_hov    = 0x6292FAFF,
  accent_act    = 0x3B6FE0FF,
  accent_soft   = 0x4C82F726,

  green         = 0x34D399FF,
  green_glow    = 0x34D39933,
  green_btn     = 0x229963FF,
  green_btn_hov = 0x2AB274FF,

  red           = 0xEF5A5AFF,
  red_soft      = 0xEF5A5A28,
  red_soft_hov  = 0xEF5A5A42,

  gold          = 0xF5B942FF,
  gold_dim      = 0x475061FF,

  -- Tinted ghost badge styles: { fill, border, text }
  badges = {
    CLAP  = { 0x14B8A622, 0x14B8A655, 0x5EEAD4FF },
    VST3  = { 0x3B82F622, 0x3B82F655, 0x93C5FDFF },
    VST2  = { 0x64748B22, 0x64748B50, 0x94A3B8FF },
    AU    = { 0xF59E0B22, 0xF59E0B55, 0xFCD34DFF },
    JSFX  = { 0xA855F722, 0xA855F755, 0xD8B4FEFF },
    LV2   = { 0x84CC1622, 0x84CC1655, 0xBEF264FF },
    OTHER = { 0x6B728020, 0x6B728044, 0x9CA3AFFF },
  },
}

local AUTO_CATEGORIES = {
  { name = "EQ",                  keys = { "eq", "equalizer", "pro-q", "nova", "pultec", "filter", "tilt", "shelf", "highpass", "lowpass", "subfilter", "bx_sub" } },
  { name = "Dynamics",            keys = { "comp", "limit", "gate", "de-ess", "deess", "transient", "maximizer", "inflator", "lala", "pro-c", "pro-l", "pro-mb", "pro-g", "ott", "leveler", "expander", "clip", "frontier", "finaltouch", "channelstrip", "channel strip", "masterdesk" } },
  { name = "Reverb",              keys = { "reverb", "verb", "room", "hall", "plate", "spring", "shimmer", "valhalla", "raumn", "zrev" } },
  { name = "Delay",               keys = { "delay", "echo", "tape", "chronodupe", "timeless", "comeback", "dubstation", "deelay", "repeat" } },
  { name = "Modulation",          keys = { "chorus", "flanger", "phaser", "tremolo", "vibrato", "rotary", "pan", "auto-pan", "autopan", "wider", "doubler", "modulation", "dizzy", "juknow" } },
  { name = "Saturation & Drive",  keys = { "saturat", "distort", "overdrive", "fuzz", "amp", "tube", "tape", "radiator", "krush", "bitcrush", "drive", "warmth", "hg-2", "hg_2", "black box", "vinyl", "burier", "chowtape" } },
  { name = "Pitch & Vocal",       keys = { "tune", "pitch", "melodyne", "graillon", "vocal", "harmon", "formant", "vocoder", "shift" } },
  { name = "Utility & Metering",  keys = { "meter", "analyzer", "scope", "tuner", "loudness", "lufs", "truepeak", "true peak", "phase", "correlation", "spectrum", "gain", "volume", "trim", "utility", "testsignal", "midi_", "midi ", "arp", "chord", "vca" } },
  { name = "Instruments",         keys = { "synth", "piano", "organ", "drum", "bass", "guitar", "cello", "violin", "strings", "brass", "kontakt", "zebra", "jexed", "dr. nine", "drnine", "tines", "sampler", "orchestra", "swam", "battery", "addictive", "analog lab", "arp 2600", "prophet", "juno" } },
}

--------------------------------------------------------------------------------
-- Helpers & Parsing
--------------------------------------------------------------------------------
local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_fx_entry(raw_name, ident)
  local fmt = "OTHER"
  local is_inst = false
  local rest = raw_name

  local prefix, body = raw_name:match("^([%w]+):%s*(.+)$")
  if prefix then
    rest = body
    if prefix == "CLAP" or prefix == "CLAPi" then
      fmt = "CLAP"
      is_inst = (prefix == "CLAPi")
    elseif prefix == "VST3" or prefix == "VST3i" then
      fmt = "VST3"
      is_inst = (prefix == "VST3i")
    elseif prefix == "VST" or prefix == "VSTi" then
      fmt = "VST2"
      is_inst = (prefix == "VSTi")
    elseif prefix == "AU" or prefix == "AUi" then
      fmt = "AU"
      is_inst = (prefix == "AUi")
    elseif prefix == "JS" then
      fmt = "JSFX"
      if ident:lower():find("inst/") or raw_name:lower():find("synth") or raw_name:lower():find("organ") or raw_name:lower():find("piano") or raw_name:lower():find("drum") then
        is_inst = true
      end
    elseif prefix == "LV2" or prefix == "LV2i" then
      fmt = "LV2"
      is_inst = (prefix == "LV2i")
    end
  end

  -- Clean trailing channel/arch tags like "(8 out)", "(64 out)", "(2->8ch)", "(x86_64)", "(mono)"
  local stripped = rest
  stripped = stripped:gsub("%s*%([%d%-%>]+ch%)", "")
  stripped = stripped:gsub("%s*%(%d+%s+out%)", "")
  stripped = stripped:gsub("%s*%(x86_64%)", "")
  stripped = stripped:gsub("%s*%(x86%)", "")
  stripped = stripped:gsub("%s*%(mono%)", "")
  stripped = stripped:gsub("%s*%(stereo%)", "")
  stripped = trim(stripped)

  local clean_name = stripped
  local developer = ""

  local name_part, dev_part = stripped:match("^(.-)%s*%(([^%(%)]+)%)%s*$")
  if name_part and dev_part and #name_part > 0 then
    clean_name = trim(name_part)
    developer = trim(dev_part)
  else
    local n2, d2 = stripped:match("^(.-)%s+by%s+(.+)$")
    if n2 and d2 then
      clean_name = trim(n2)
      developer = trim(d2)
    end
  end

  if fmt == "AU" and developer == "" then
    local au_dev, au_name = clean_name:match("^([^:]+):%s*(.+)$")
    if au_dev and au_name then
      developer = trim(au_dev)
      clean_name = trim(au_name)
    end
  end

  local fmt_label = fmt
  if fmt == "OTHER" and (raw_name == "Container" or raw_name == "Video processor") then
    fmt_label = "REAPER"
    developer = "Cockos"
  end

  local norm = clean_name:lower()
  norm = norm:gsub("%s*%([^%)]*%)", "")
  norm = norm:gsub("[%s%-%_%.]+", "")

  return {
    raw_name   = raw_name,
    ident      = ident,
    name       = clean_name,
    developer  = developer,
    format     = fmt,
    fmt_label  = fmt_label,
    fx_type    = FORMAT_TO_TYPE[fmt] or 3,
    is_inst    = is_inst,
    norm_key   = norm,
    search_str = (clean_name .. " " .. developer .. " " .. fmt .. " " .. raw_name .. " " .. ident):lower(),
  }
end

--------------------------------------------------------------------------------
-- INI Parser / Writer
--------------------------------------------------------------------------------
local function read_ini_sections(path)
  local sections = {}
  local order = {}
  local f = io.open(path, "r")
  if not f then return sections, order end

  local cur_name = nil
  for line in f:lines() do
    line = line:gsub("\r$", "")
    local sec = line:match("^%[(.+)%]$")
    if sec then
      cur_name = sec
      if not sections[cur_name] then
        sections[cur_name] = {}
        order[#order + 1] = cur_name
      end
    elseif cur_name then
      local k, v = line:match("^([^=]+)=(.*)$")
      if k then
        sections[cur_name][k] = v
      end
    end
  end
  f:close()
  return sections, order
end

local function load_fxtags()
  local tags = {}
  local sections = read_ini_sections(FXTAGS_PATH)
  if sections["category"] then
    for k, v in pairs(sections["category"]) do
      tags[k:lower()] = v
    end
  end
  return tags
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
local state = {
  plugins = {},
  by_ident = {},
  dup_keys = {},
  hidden_set = {},
  hidden_extra = {},
  folders = {},
  other_sections = {},
  other_order = {},
  fxtags = {},

  toolboxes = {},
  active_toolbox = nil,
  search_all_override = false,

  view = "visible",
  search = "",
  fmt_filter = "ALL",
  inst_only = false,
  selected = {},
  last_clicked_idx = nil,
  dirty = false,
  undo_stack = {},
  status_msg = "Double-click any plugin to add it to the selected track.",
  status_is_warn = false,

  new_folder_name = "",
  open_new_folder_popup = false,
  rename_folder_idx = nil,
  rename_folder_name = "",
  open_rename_folder_popup = false,

  open_manage_toolboxes = false,
  tb_selected_idx = 1,
  tb_new_name = "",
}

--------------------------------------------------------------------------------
-- Toolboxes
--------------------------------------------------------------------------------
local function get_toolbox_by_name(name)
  if not name then return nil end
  for idx, tb in ipairs(state.toolboxes) do
    if tb.name == name then return tb, idx end
  end
  return nil, nil
end

local function save_toolboxes()
  local out = {}
  out[#out + 1] = "[Toolboxes]"
  out[#out + 1] = "Count=" .. #state.toolboxes
  for i, tb in ipairs(state.toolboxes) do
    out[#out + 1] = "Name" .. (i - 1) .. "=" .. tb.name
  end
  out[#out + 1] = ""

  for i, tb in ipairs(state.toolboxes) do
    out[#out + 1] = "[Toolbox" .. (i - 1) .. "]"
    local flds = {}
    for fn in pairs(tb.folder_set) do flds[#flds + 1] = fn end
    table.sort(flds)
    out[#out + 1] = "FolderCount=" .. #flds
    for j, fn in ipairs(flds) do
      out[#out + 1] = "Folder" .. (j - 1) .. "=" .. fn
    end

    local items = {}
    for id in pairs(tb.item_set) do items[#items + 1] = id end
    table.sort(items)
    out[#out + 1] = "ItemCount=" .. #items
    for j, id in ipairs(items) do
      out[#out + 1] = "Item" .. (j - 1) .. "=" .. id
    end
    out[#out + 1] = ""
  end

  local f = io.open(TOOLBOXES_PATH, "wb")
  if f then
    f:write(table.concat(out, "\n"))
    f:close()
  end
end

local function load_toolboxes()
  state.toolboxes = {}
  local sections = read_ini_sections(TOOLBOXES_PATH)
  local meta = sections["Toolboxes"]
  if meta then
    local cnt = tonumber(meta["Count"]) or 0
    for i = 0, cnt - 1 do
      local name = meta["Name" .. i]
      if name and name ~= "" then
        local sec = sections["Toolbox" .. i] or {}
        local folder_set = {}
        local fcnt = tonumber(sec["FolderCount"]) or 0
        for j = 0, fcnt - 1 do
          local fn = sec["Folder" .. j]
          if fn then folder_set[fn] = true end
        end
        local item_set = {}
        local icnt = tonumber(sec["ItemCount"]) or 0
        for j = 0, icnt - 1 do
          local id = sec["Item" .. j]
          if id then item_set[id] = true end
        end
        state.toolboxes[#state.toolboxes + 1] = {
          name = name,
          folder_set = folder_set,
          item_set = item_set,
        }
      end
    end
  end

  local ok, proj_tb = reaper.GetProjExtState(0, "FXOrganizer", "toolbox")
  if ok > 0 and proj_tb ~= "" and get_toolbox_by_name(proj_tb) then
    state.active_toolbox = proj_tb
  else
    state.active_toolbox = nil
  end
end

local function set_active_toolbox(name)
  state.active_toolbox = name
  state.selected = {}
  state.last_clicked_idx = nil
  reaper.SetProjExtState(0, "FXOrganizer", "toolbox", name or "")
  if name then
    state.status_msg = "Toolbox: " .. name .. " (remembered for this project)"
  else
    state.status_msg = "Showing all plugins"
  end
  state.status_is_warn = false
end

local function plugin_in_toolbox(p, tb)
  if not tb then return true end
  if tb.item_set[p.ident] then return true end
  for _, fld in ipairs(state.folders) do
    if tb.folder_set[fld.name] and fld.item_set[p.ident] then
      return true
    end
  end
  return false
end

--------------------------------------------------------------------------------
-- Data Management
--------------------------------------------------------------------------------
local function rebuild_duplicate_counts()
  local counts = {}
  for _, p in ipairs(state.plugins) do
    if p.norm_key ~= "" then
      counts[p.norm_key] = (counts[p.norm_key] or 0) + 1
    end
  end
  state.dup_keys = counts
end

local function is_in_any_folder(ident)
  for _, fld in ipairs(state.folders) do
    if fld.item_set[ident] then return true end
  end
  return false
end

local function get_plugin_folders(ident)
  local list = {}
  for _, fld in ipairs(state.folders) do
    if fld.item_set[ident] then
      list[#list + 1] = fld.name
    end
  end
  return list
end

local function ensure_folder(name)
  for idx, fld in ipairs(state.folders) do
    if fld.name:lower() == name:lower() then
      return fld, idx
    end
  end
  local max_id = -1
  for _, fld in ipairs(state.folders) do
    if fld.id > max_id then max_id = fld.id end
  end
  local fld = {
    id = max_id + 1,
    name = name,
    items = {},
    item_set = {},
  }
  state.folders[#state.folders + 1] = fld
  return fld, #state.folders
end

local function add_to_folder(fld, ident, fx_type)
  if not fld.item_set[ident] then
    fld.item_set[ident] = true
    fld.items[#fld.items + 1] = { ident = ident, fx_type = fx_type or 3 }
    state.dirty = true
    return true
  end
  return false
end

local function remove_from_folder(fld, ident)
  if not fld.item_set[ident] then return false end
  fld.item_set[ident] = nil
  for i = #fld.items, 1, -1 do
    if fld.items[i].ident == ident then
      table.remove(fld.items, i)
      break
    end
  end
  state.dirty = true
  return true
end

local function deep_copy_folders(folders)
  local copy = {}
  for i, fld in ipairs(folders) do
    local items = {}
    local item_set = {}
    for j, it in ipairs(fld.items) do
      items[j] = { ident = it.ident, fx_type = it.fx_type }
      item_set[it.ident] = true
    end
    copy[i] = { id = fld.id, name = fld.name, items = items, item_set = item_set }
  end
  return copy
end

local function push_undo(label)
  local hcopy = {}
  for k, v in pairs(state.hidden_set) do hcopy[k] = v end
  state.undo_stack[#state.undo_stack + 1] = {
    label = label or "Change",
    hidden_set = hcopy,
    folders = deep_copy_folders(state.folders),
    dirty = state.dirty,
  }
  if #state.undo_stack > 40 then
    table.remove(state.undo_stack, 1)
  end
end

local function perform_undo()
  local n = #state.undo_stack
  if n == 0 then return end
  local snap = table.remove(state.undo_stack, n)
  state.hidden_set = snap.hidden_set
  state.folders = snap.folders
  state.dirty = snap.dirty
  state.selected = {}
  state.last_clicked_idx = nil
  state.status_msg = "Undid: " .. snap.label
  state.status_is_warn = false
end

local function toggle_favorite(p)
  push_undo("Toggle Favorite (" .. p.name .. ")")
  local fav = ensure_folder("Favorites")
  if fav.item_set[p.ident] then
    remove_from_folder(fav, p.ident)
  else
    add_to_folder(fav, p.ident, p.fx_type)
  end
end

local function load_plugin_caches()
  local jsfx_map = {}
  local au_map   = {}
  local vst_map  = {}
  local clap_map = {}

  -- 1. JSFX cache (reaper-jsfx.ini)
  local jf = io.open(RESOURCE_PATH .. SEP .. "reaper-jsfx.ini", "r")
  if jf then
    for line in jf:lines() do
      line = line:gsub("\r$", "")
      local id, disp = line:match('^NAME%s+([^%s"]+)%s+"([^"]+)"')
      if not id then
        id, disp = line:match('^NAME%s+"([^"]+)"%s+"([^"]+)"')
      end
      if id and disp then
        jsfx_map[id] = disp
      end
    end
    jf:close()
  end

  -- 2. AU cache (macOS)
  local au_files = { "reaper-auplugins_arm64.ini", "reaper-auplugins64.ini", "reaper-auplugins_x86_64.ini" }
  for _, fn in ipairs(au_files) do
    local secs = read_ini_sections(RESOURCE_PATH .. SEP .. fn)
    if secs["auplugins"] then
      for k, v in pairs(secs["auplugins"]) do
        local is_inst = v:find("<inst>") ~= nil
        au_map[k] = (is_inst and "AUi: " or "AU: ") .. k
      end
    end
  end

  -- 3. VST/VST3 cache
  local vst_files = IS_MAC
    and { "reaper-vstplugins_arm64.ini", "reaper-vstplugins64.ini" }
    or  { "reaper-vstplugins64.ini", "reaper-vstplugins.ini" }
  for _, fn in ipairs(vst_files) do
    local secs = read_ini_sections(RESOURCE_PATH .. SEP .. fn)
    if secs["vstcache"] then
      for k, v in pairs(secs["vstcache"]) do
        local disp = v:match("^[^,]+,[^,]+,(.+)$")
        if disp and disp ~= "" then
          local is_inst = disp:find("!!!VSTi") ~= nil
          disp = disp:gsub("!!!VSTi", "")
          local is_vst3 = k:lower():find("%.vst3") ~= nil
          local pfx = is_vst3 and (is_inst and "VST3i: " or "VST3: ") or (is_inst and "VSTi: " or "VST: ")
          vst_map[k:lower()] = pfx .. disp
        end
      end
    end
  end

  -- 4. CLAP cache
  local clap_files = IS_MAC
    and { "reaper-clap-macos-aarch64.ini", "reaper-clap-macos-x86_64.ini" }
    or  { "reaper-clap-win64.ini", "reaper-clap-linux-x86_64.ini" }
  for _, fn in ipairs(clap_files) do
    local secs = read_ini_sections(RESOURCE_PATH .. SEP .. fn)
    for _, kv in pairs(secs) do
      for k, v in pairs(kv) do
        if k ~= "_" then
          local flags, disp = v:match("^(%d+)|(.+)$")
          if disp then
            local is_inst = (tonumber(flags) or 0) == 1
            clap_map[k] = (is_inst and "CLAPi: " or "CLAP: ") .. disp
          end
        end
      end
    end
  end

  return { jsfx = jsfx_map, au = au_map, vst = vst_map, clap = clap_map }
end

local function resolve_hidden_raw_name(ident, fx_type, caches)
  if fx_type == 2 then
    return caches.jsfx[ident] or ("JS: " .. (ident:match("([^/\\]+)$") or ident))
  elseif fx_type == 5 then
    return caches.au[ident] or ("AU: " .. ident)
  elseif fx_type == 7 then
    return caches.clap[ident] or ("CLAP: " .. ident)
  elseif fx_type == 3 then
    local base = (ident:match("([^/\\]+)$") or ident):gsub("<.*$", "")
    local key1 = base:lower()
    local key2 = base:gsub("%s+", "_"):lower()
    if caches.vst[key1] then return caches.vst[key1] end
    if caches.vst[key2] then return caches.vst[key2] end
    local is_vst3 = base:lower():find("%.vst3") ~= nil
    local clean = base:gsub("%.vst3$", ""):gsub("%.vst$", ""):gsub("%.dylib$", ""):gsub("%.dll$", "")
    return (is_vst3 and "VST3: " or "VST: ") .. clean
  elseif fx_type == 6 then
    return "LV2: " .. ident
  end
  return ident
end

local function load_all()
  state.plugins = {}
  state.by_ident = {}
  state.hidden_set = {}
  state.hidden_extra = {}
  state.folders = {}
  state.other_sections = {}
  state.other_order = {}
  state.selected = {}
  state.last_clicked_idx = nil
  state.dirty = false
  state.undo_stack = {}

  local i = 0
  while true do
    local ok, name, ident = reaper.EnumInstalledFX(i)
    if not ok then break end
    if name and ident and not state.by_ident[ident] then
      local p = parse_fx_entry(name, ident)
      state.plugins[#state.plugins + 1] = p
      state.by_ident[ident] = p
    end
    i = i + 1
  end

  local caches = load_plugin_caches()
  state.fxtags = load_fxtags()

  local sections, order = read_ini_sections(FXFOLDERS_PATH)

  local folders_sec = sections["Folders"] or {}
  local nb_folders = tonumber(folders_sec["NbFolders"]) or 0
  local managed_folder_secs = {}
  for idx = 0, nb_folders - 1 do
    local id = tonumber(folders_sec["Id" .. idx]) or idx
    local name = folders_sec["Name" .. idx] or ("Folder " .. idx)
    local sec_name = "Folder" .. id
    managed_folder_secs[sec_name] = true
    local fsec = sections[sec_name] or {}
    local nb = tonumber(fsec["Nb"]) or 0
    local items = {}
    local item_set = {}
    for j = 0, nb - 1 do
      local it = fsec["Item" .. j]
      local tp = tonumber(fsec["Type" .. j]) or 3
      if it and not item_set[it] then
        item_set[it] = true
        items[#items + 1] = { ident = it, fx_type = tp }
      end
    end
    state.folders[#state.folders + 1] = {
      id = id,
      name = name,
      items = items,
      item_set = item_set,
    }
  end

  -- REAPER 7's EnumInstalledFX skips plugins already in [HiddenFX].
  -- Reconstruct them from REAPER's plugin caches so they remain visible in Hidden/All views.
  local hsec = sections["HiddenFX"] or {}
  local hnb = tonumber(hsec["Nb"]) or 0
  for j = 0, hnb - 1 do
    local it = hsec["Item" .. j]
    local tp = tonumber(hsec["Type" .. j]) or 3
    if it then
      if not state.by_ident[it] then
        local raw_name = resolve_hidden_raw_name(it, tp, caches)
        local p = parse_fx_entry(raw_name, it)
        p.fx_type = tp
        state.plugins[#state.plugins + 1] = p
        state.by_ident[it] = p
      end
      state.hidden_set[it] = true
    end
  end

  table.sort(state.plugins, function(a, b)
    local al, bl = a.name:lower(), b.name:lower()
    if al ~= bl then return al < bl end
    return (FORMAT_PRIORITY[a.format] or 9) < (FORMAT_PRIORITY[b.format] or 9)
  end)

  rebuild_duplicate_counts()

  for _, sec_name in ipairs(order) do
    if sec_name ~= "Folders" and sec_name ~= "HiddenFX" and not managed_folder_secs[sec_name] then
      state.other_sections[sec_name] = sections[sec_name]
      state.other_order[#state.other_order + 1] = sec_name
    end
  end

  load_toolboxes()
end

local function save_all()
  local src = io.open(FXFOLDERS_PATH, "rb")
  if src then
    local content = src:read("*a")
    src:close()
    local bak = io.open(FXFOLDERS_PATH .. ".bak", "wb")
    if bak then
      bak:write(content)
      bak:close()
    end
  end

  local out = {}
  local function emit_section(sec_name, kv)
    out[#out + 1] = "[" .. sec_name .. "]"
    local keys = {}
    for k in pairs(kv) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
      out[#out + 1] = k .. "=" .. kv[k]
    end
    out[#out + 1] = ""
  end

  for _, sec_name in ipairs(state.other_order) do
    if sec_name ~= "HiddenFX_AutoAdded" then
      emit_section(sec_name, state.other_sections[sec_name])
    end
  end

  for idx, fld in ipairs(state.folders) do
    fld.id = idx - 1
    out[#out + 1] = "[Folder" .. fld.id .. "]"
    for j, it in ipairs(fld.items) do
      out[#out + 1] = "Item" .. (j - 1) .. "=" .. it.ident
    end
    out[#out + 1] = "Nb=" .. #fld.items
    for j, it in ipairs(fld.items) do
      out[#out + 1] = "Type" .. (j - 1) .. "=" .. (it.fx_type or 3)
    end
    out[#out + 1] = ""
  end

  out[#out + 1] = "[Folders]"
  for idx, fld in ipairs(state.folders) do
    out[#out + 1] = "Id" .. (idx - 1) .. "=" .. fld.id
  end
  for idx, fld in ipairs(state.folders) do
    out[#out + 1] = "Name" .. (idx - 1) .. "=" .. fld.name
  end
  out[#out + 1] = "NbFolders=" .. #state.folders
  out[#out + 1] = ""

  local hidden_list = {}
  for _, p in ipairs(state.plugins) do
    if state.hidden_set[p.ident] then
      hidden_list[#hidden_list + 1] = { ident = p.ident, fx_type = p.fx_type }
    end
  end
  for _, ex in ipairs(state.hidden_extra) do
    hidden_list[#hidden_list + 1] = ex
  end

  out[#out + 1] = "[HiddenFX]"
  for j, it in ipairs(hidden_list) do
    out[#out + 1] = "Item" .. (j - 1) .. "=" .. it.ident
  end
  out[#out + 1] = "Nb=" .. #hidden_list
  for j, it in ipairs(hidden_list) do
    out[#out + 1] = "Type" .. (j - 1) .. "=" .. (it.fx_type or 3)
  end
  out[#out + 1] = ""

  if state.other_sections["HiddenFX_AutoAdded"] then
    emit_section("HiddenFX_AutoAdded", state.other_sections["HiddenFX_AutoAdded"])
  end

  local f, err = io.open(FXFOLDERS_PATH, "wb")
  if not f then
    state.status_msg = "Error saving: " .. tostring(err)
    state.status_is_warn = true
    return false
  end
  f:write(table.concat(out, "\r\n"))
  f:close()

  save_toolboxes()
  state.dirty = false
  state.status_msg = "Saved with backup. Restart REAPER to sync native FX Browser."
  state.status_is_warn = false
  return true
end

local function add_fx_to_selected_tracks(p)
  local cnt = reaper.CountSelectedTracks(0)
  if cnt == 0 then
    state.status_msg = "Select a track in REAPER first to add '" .. p.name .. "'."
    state.status_is_warn = true
    return
  end
  reaper.Undo_BeginBlock()
  local added_cnt = 0
  for i = 0, cnt - 1 do
    local tr = reaper.GetSelectedTrack(0, i)
    local fx_idx = reaper.TrackFX_AddByName(tr, p.raw_name, false, -1)
    if fx_idx < 0 then
      fx_idx = reaper.TrackFX_AddByName(tr, p.ident, false, -1)
    end
    if fx_idx >= 0 then
      added_cnt = added_cnt + 1
      if cnt == 1 then
        reaper.TrackFX_Show(tr, fx_idx, 3)
      end
    end
  end
  reaper.Undo_EndBlock("Add FX: " .. p.name, -1)
  if added_cnt > 0 then
    state.status_msg = string.format("Added '%s' to %d track(s).", p.name, added_cnt)
    state.status_is_warn = false
  else
    state.status_msg = "Could not load FX: " .. p.raw_name
    state.status_is_warn = true
  end
end

local function save_and_restart_reaper()
  if not save_all() then return end
  if IS_MAC then
    os.execute('(sleep 1; open -a REAPER) >/dev/null 2>&1 &')
  elseif IS_WIN then
    local exe = reaper.GetExePath() .. "\\reaper.exe"
    os.execute('start "" /min cmd /c timeout /t 2 /nobreak ^>nul ^&^& start "" "' .. exe .. '"')
  else
    local exe = reaper.GetExePath() .. "/reaper"
    os.execute('(sleep 1; "' .. exe .. '") >/dev/null 2>&1 &')
  end
  reaper.Main_OnCommand(40004, 0)
end

--------------------------------------------------------------------------------
-- Smart Cleanup Actions
--------------------------------------------------------------------------------
local function action_deduplicate()
  push_undo("Deduplicate")
  local groups = {}
  for _, p in ipairs(state.plugins) do
    if p.norm_key ~= "" then
      if not groups[p.norm_key] then groups[p.norm_key] = {} end
      local g = groups[p.norm_key]
      g[#g + 1] = p
    end
  end

  local hidden_count = 0
  for _, g in pairs(groups) do
    if #g > 1 then
      table.sort(g, function(a, b)
        local pa = FORMAT_PRIORITY[a.format] or 9
        local pb = FORMAT_PRIORITY[b.format] or 9
        if pa ~= pb then return pa < pb end
        return a.raw_name < b.raw_name
      end)
      for k = 2, #g do
        if not state.hidden_set[g[k].ident] then
          state.hidden_set[g[k].ident] = true
          hidden_count = hidden_count + 1
        end
      end
    end
  end

  if hidden_count > 0 then
    -- Snapshot was taken before loop if needed; push_undo is called at entry
    state.dirty = true
    state.status_msg = string.format("Hid %d duplicates (kept CLAP > VST3 > VST2 > AU).", hidden_count)
  else
    state.status_msg = "No visible duplicates found."
  end
  state.status_is_warn = false
end

local function action_hide_apple_au()
  push_undo("Hide Apple AU")
  local count = 0
  for _, p in ipairs(state.plugins) do
    if p.format == "AU" and p.developer:lower():find("apple") then
      if not state.hidden_set[p.ident] then
        state.hidden_set[p.ident] = true
        count = count + 1
      end
    end
  end
  if count > 0 then
    state.dirty = true
    state.status_msg = string.format("Hid %d built-in Apple AU plugins.", count)
  else
    state.status_msg = "All Apple AU plugins are already hidden."
  end
  state.status_is_warn = false
end

local function action_clean_dead()
  push_undo("Clean Dead Entries")
  local removed = 0
  for _, fld in ipairs(state.folders) do
    for i = #fld.items, 1, -1 do
      local it = fld.items[i]
      if not state.by_ident[it.ident] then
        fld.item_set[it.ident] = nil
        table.remove(fld.items, i)
        removed = removed + 1
      end
    end
  end
  local dead_hidden = #state.hidden_extra
  if dead_hidden > 0 then
    state.hidden_extra = {}
    removed = removed + dead_hidden
  end
  if removed > 0 then
    state.dirty = true
    state.status_msg = string.format("Cleaned %d stale/uninstalled entries.", removed)
  else
    state.status_msg = "No dead entries found."
  end
  state.status_is_warn = false
end

local function detect_category(p)
  if p.is_inst then return "Instruments" end

  local fname = p.ident:match("([^/\\]+)$") or p.ident
  local tag_key = fname:gsub("%s+", "_"):lower()
  local tag = state.fxtags[tag_key] or state.fxtags[fname:lower()]
  if tag then
    local tl = tag:lower()
    if tl:find("eq") then return "EQ" end
    if tl:find("dynamic") or tl:find("comp") or tl:find("limit") or tl:find("gate") then return "Dynamics" end
    if tl:find("reverb") then return "Reverb" end
    if tl:find("delay") then return "Delay" end
    if tl:find("mod") or tl:find("chorus") or tl:find("spatial") then return "Modulation" end
    if tl:find("distort") or tl:find("satur") or tl:find("amp") then return "Saturation & Drive" end
    if tl:find("pitch") or tl:find("vocal") then return "Pitch & Vocal" end
    if tl:find("synth") or tl:find("inst") then return "Instruments" end
    if tl:find("util") or tl:find("meter") or tl:find("analyz") then return "Utility & Metering" end
  end

  local hay = (p.name .. " " .. p.ident):lower()
  for _, rule in ipairs(AUTO_CATEGORIES) do
    for _, kw in ipairs(rule.keys) do
      if hay:find(kw, 1, true) then
        return rule.name
      end
    end
  end
  return nil
end

local function action_auto_categorize()
  push_undo("Auto-Categorize")
  local added = 0
  for _, p in ipairs(state.plugins) do
    if not state.hidden_set[p.ident] then
      local cat = detect_category(p)
      if cat then
        local fld = ensure_folder(cat)
        if add_to_folder(fld, p.ident, p.fx_type) then
          added = added + 1
        end
      end
    end
  end
  if added > 0 then
    state.dirty = true
    state.status_msg = string.format("Auto-categorized %d visible plugins.", added)
  else
    state.status_msg = "All detectable visible plugins are already categorized."
  end
  state.status_is_warn = false
end

--------------------------------------------------------------------------------
-- Filtering
--------------------------------------------------------------------------------
local function get_filtered_plugins()
  local res = {}
  local q = trim(state.search):lower()
  local active_folder = nil
  local fidx = state.view:match("^folder:(%d+)$")
  if fidx then
    active_folder = state.folders[tonumber(fidx)]
  end

  local active_tb = get_toolbox_by_name(state.active_toolbox)
  local apply_tb = (active_tb ~= nil) and not (state.search_all_override and q ~= "")

  for _, p in ipairs(state.plugins) do
    local hidden = state.hidden_set[p.ident] == true
    local pass = true

    if apply_tb and not plugin_in_toolbox(p, active_tb) then
      pass = false
    end

    if pass then
      if state.view == "visible" and hidden then pass = false
      elseif state.view == "hidden" and not hidden then pass = false
      elseif state.view == "duplicates" and (state.dup_keys[p.norm_key] or 0) <= 1 then pass = false
      elseif state.view == "uncategorized" and (hidden or is_in_any_folder(p.ident)) then pass = false
      elseif active_folder and not active_folder.item_set[p.ident] then pass = false
      end
    end

    if pass and state.fmt_filter ~= "ALL" and p.format ~= state.fmt_filter then
      pass = false
    end
    if pass and state.inst_only and not p.is_inst then
      pass = false
    end
    if pass and q ~= "" and not p.search_str:find(q, 1, true) then
      pass = false
    end

    if pass then
      res[#res + 1] = p
    end
  end
  return res, active_folder, active_tb
end

local function count_selected()
  local n = 0
  for _ in pairs(state.selected) do n = n + 1 end
  return n
end

local function bulk_set_hidden(hide_val)
  push_undo(hide_val and "Hide Selected" or "Show Selected")
  local n = 0
  for ident in pairs(state.selected) do
    if hide_val then
      if not state.hidden_set[ident] then
        state.hidden_set[ident] = true
        n = n + 1
      end
    else
      if state.hidden_set[ident] then
        state.hidden_set[ident] = nil
        n = n + 1
      end
    end
  end
  if n > 0 then
    state.dirty = true
    state.status_msg = string.format("%s %d selected plugins.", hide_val and "Hid" or "Unhid", n)
  end
end

--------------------------------------------------------------------------------
-- Custom Vector Drawing Primitives (ReaImGui DrawList)
--------------------------------------------------------------------------------
local ctx = ImGui.CreateContext("REAPER FX Organizer")
local font_main, font_small, font_bold = nil, nil, nil
pcall(function()
  font_main  = ImGui.CreateFont("sans-serif", 14)
  font_small = ImGui.CreateFont("sans-serif", 11)
  font_bold  = ImGui.CreateFont("sans-serif", 14, ImGui.FontFlags_Bold)
  if font_main  then ImGui.Attach(ctx, font_main) end
  if font_small then ImGui.Attach(ctx, font_small) end
  if font_bold  then ImGui.Attach(ctx, font_bold) end
end)

load_all()

-- Clean clickable visibility dot (emerald glowing dot = visible, hollow ring = hidden)
local function draw_status_dot(id, is_hidden)
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local w, h = 24, 22
  local clicked = ImGui.InvisibleButton(ctx, id, w, h)
  local hovered = ImGui.IsItemHovered(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local cx, cy = x + w * 0.5, y + h * 0.5

  if hovered then
    ImGui.DrawList_AddCircleFilled(dl, cx, cy, 9, 0xFFFFFF14, 16)
    ImGui.SetTooltip(ctx, is_hidden and "Hidden (click to show)" or "Visible (click to hide)")
  end

  if is_hidden then
    ImGui.DrawList_AddCircle(dl, cx, cy, 4.2, hovered and C.text_secondary or C.text_muted, 16, 1.4)
  else
    ImGui.DrawList_AddCircleFilled(dl, cx, cy, 7.0, C.green_glow, 16)
    ImGui.DrawList_AddCircleFilled(dl, cx, cy, 3.8, C.green, 16)
  end
  return clicked
end

-- Crisp 5-point vector star for Favorites
local function draw_star_button(id, is_fav)
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local w, h = 24, 22
  local clicked = ImGui.InvisibleButton(ctx, id, w, h)
  local hovered = ImGui.IsItemHovered(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local cx, cy = x + w * 0.5, y + h * 0.5

  if hovered then
    ImGui.DrawList_AddCircleFilled(dl, cx, cy, 9, 0xFFFFFF14, 16)
    ImGui.SetTooltip(ctx, is_fav and "Remove from Favorites" or "Add to Favorites")
  end

  local r_out, r_in = 5.6, 2.5
  local col = is_fav and C.gold or (hovered and C.text_secondary or 0x3A4150FF)

  -- Draw 5 triangles from center to star vertices for a crisp filled star
  local pts = {}
  for i = 0, 9 do
    local ang = -math.pi / 2 + i * (math.pi / 5)
    local r = (i % 2 == 0) and r_out or r_in
    pts[i + 1] = { cx + math.cos(ang) * r, cy + math.sin(ang) * r }
  end

  if is_fav then
    for i = 1, 10 do
      local nxt = (i % 10) + 1
      ImGui.DrawList_AddTriangleFilled(dl, cx, cy, pts[i][1], pts[i][2], pts[nxt][1], pts[nxt][2], col)
    end
  else
    for i = 1, 10 do
      local nxt = (i % 10) + 1
      ImGui.DrawList_AddLine(dl, pts[i][1], pts[i][2], pts[nxt][1], pts[nxt][2], col, 1.1)
    end
  end
  return clicked
end

-- Tinted ghost pill badge (no solid loud box)
local function draw_ghost_pill(text, style_tbl)
  local fill, border, txt_col = style_tbl[1], style_tbl[2], style_tbl[3]
  if font_small then ImGui.PushFont(ctx, font_small) end
  local tw, th = ImGui.CalcTextSize(ctx, text)
  local px, py = 7, 3
  local w, h = tw + px * 2, th + py * 2
  local x, y = ImGui.GetCursorScreenPos(ctx)
  y = y + 2
  local dl = ImGui.GetWindowDrawList(ctx)
  ImGui.DrawList_AddRectFilled(dl, x, y, x + w, y + h, fill, 4)
  ImGui.DrawList_AddRect(dl, x, y, x + w, y + h, border, 4, 0, 1.0)
  ImGui.DrawList_AddText(dl, x + px, y + py, txt_col, text)
  ImGui.Dummy(ctx, w, h + 2)
  if font_small then ImGui.PopFont(ctx) end
end

-- Subtle folder chip pill
local function draw_folder_chip(text)
  if font_small then ImGui.PushFont(ctx, font_small) end
  local tw, th = ImGui.CalcTextSize(ctx, text)
  local px, py = 6, 2
  local w, h = tw + px * 2, th + py * 2
  local x, y = ImGui.GetCursorScreenPos(ctx)
  y = y + 3
  local dl = ImGui.GetWindowDrawList(ctx)
  ImGui.DrawList_AddRectFilled(dl, x, y, x + w, y + h, 0xFFFFFF0D, 4)
  ImGui.DrawList_AddRect(dl, x, y, x + w, y + h, 0xFFFFFF18, 4, 0, 1.0)
  ImGui.DrawList_AddText(dl, x + px, y + py, C.text_secondary, text)
  ImGui.Dummy(ctx, w, h + 3)
  if font_small then ImGui.PopFont(ctx) end
end

-- Custom rounded sidebar nav item with right-aligned count pill
local function draw_sidebar_item(id, label, cnt, active)
  local avail_w = ImGui.GetContentRegionAvail(ctx)
  local h = 28
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local clicked = ImGui.InvisibleButton(ctx, "##sb_" .. id, avail_w, h)
  local hovered = ImGui.IsItemHovered(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)

  if active then
    ImGui.DrawList_AddRectFilled(dl, x, y, x + avail_w, y + h, C.accent_soft, 6)
    ImGui.DrawList_AddRectFilled(dl, x, y + 6, x + 3, y + h - 6, C.accent, 2)
  elseif hovered then
    ImGui.DrawList_AddRectFilled(dl, x, y, x + avail_w, y + h, 0xFFFFFF0A, 6)
  end

  local txt_col = active and C.text_primary or (hovered and C.text_primary or C.text_secondary)
  local _, th = ImGui.CalcTextSize(ctx, label)
  ImGui.DrawList_AddText(dl, x + 12, y + (h - th) * 0.5, txt_col, label)

  -- Right-aligned subtle count
  if cnt ~= nil then
    if font_small then ImGui.PushFont(ctx, font_small) end
    local cnt_str = tostring(cnt)
    local cw, ch = ImGui.CalcTextSize(ctx, cnt_str)
    local pill_col = active and 0x4C82F740 or 0xFFFFFF0C
    local cnt_col = active and 0xA8C5FFFF or C.text_muted
    local px, py = 6, 2
    local rx2 = x + avail_w - 8
    local rx1 = rx2 - cw - px * 2
    local ry1 = y + (h - ch) * 0.5 - py
    local ry2 = ry1 + ch + py * 2
    ImGui.DrawList_AddRectFilled(dl, rx1, ry1, rx2, ry2, pill_col, 8)
    ImGui.DrawList_AddText(dl, rx1 + px, ry1 + py, cnt_col, cnt_str)
    if font_small then ImGui.PopFont(ctx) end
  end

  return clicked
end

--------------------------------------------------------------------------------
-- Theme
--------------------------------------------------------------------------------
local function push_theme()
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowRounding, 10)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ChildRounding, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FrameRounding, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_PopupRounding, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_GrabRounding, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ScrollbarRounding, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ScrollbarSize, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowPadding, 14, 14)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 10, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ItemSpacing, 8, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_CellPadding, 8, 6)

  ImGui.PushStyleColor(ctx, ImGui.Col_WindowBg, C.bg_app)
  ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_surface)
  ImGui.PushStyleColor(ctx, ImGui.Col_PopupBg, 0x1A1E27FF)
  ImGui.PushStyleColor(ctx, ImGui.Col_Border, C.border)
  ImGui.PushStyleColor(ctx, ImGui.Col_Separator, C.border)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_primary)
  ImGui.PushStyleColor(ctx, ImGui.Col_TextDisabled, C.text_muted)
  ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, C.bg_elevated)
  ImGui.PushStyleColor(ctx, ImGui.Col_FrameBgHovered, C.bg_hover)
  ImGui.PushStyleColor(ctx, ImGui.Col_FrameBgActive, C.bg_active)
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.bg_elevated)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.bg_hover)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, C.bg_active)
  ImGui.PushStyleColor(ctx, ImGui.Col_Header, C.bg_selected)
  ImGui.PushStyleColor(ctx, ImGui.Col_HeaderHovered, 0xFFFFFF0E)
  ImGui.PushStyleColor(ctx, ImGui.Col_HeaderActive, C.bg_selected)
  ImGui.PushStyleColor(ctx, ImGui.Col_TableHeaderBg, C.bg_surface)
  ImGui.PushStyleColor(ctx, ImGui.Col_TableRowBg, 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_TableRowBgAlt, 0xFFFFFF04)
  ImGui.PushStyleColor(ctx, ImGui.Col_TableBorderLight, C.hairline)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarBg, 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarGrab, 0xFFFFFF1F)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarGrabHovered, 0xFFFFFF38)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarGrabActive, 0xFFFFFF55)
  ImGui.PushStyleColor(ctx, ImGui.Col_CheckMark, C.accent)
end

local function pop_theme()
  ImGui.PopStyleColor(ctx, 25)
  ImGui.PopStyleVar(ctx, 11)
end

local function draw_section_label(text)
  if font_small then ImGui.PushFont(ctx, font_small) end
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
  ImGui.Text(ctx, "  " .. text)
  ImGui.PopStyleColor(ctx, 1)
  if font_small then ImGui.PopFont(ctx) end
end

--------------------------------------------------------------------------------
-- Sidebar (Clean, breathing navigation)
--------------------------------------------------------------------------------
local function draw_sidebar(counts)
  ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_sidebar)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowPadding, 10, 12)
  if ImGui.BeginChild(ctx, "Sidebar", 232, -44, ImGui.ChildFlags_Border) then
    local bw = ImGui.GetContentRegionAvail(ctx)

    -- Toolbox selector
    draw_section_label("TOOLBOX")
    ImGui.Dummy(ctx, 0, 1)
    local preview = state.active_toolbox or "All Plugins"
    ImGui.SetNextItemWidth(ctx, bw)
    if state.active_toolbox then
      ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, C.accent_soft)
      ImGui.PushStyleColor(ctx, ImGui.Col_Border, C.accent)
    end
    if ImGui.BeginCombo(ctx, "##toolbox_combo", preview) then
      if ImGui.Selectable(ctx, "All Plugins (Default)", state.active_toolbox == nil) then
        set_active_toolbox(nil)
      end
      for _, tb in ipairs(state.toolboxes) do
        if ImGui.Selectable(ctx, tb.name, state.active_toolbox == tb.name) then
          set_active_toolbox(tb.name)
        end
      end
      ImGui.Separator(ctx)
      if ImGui.Selectable(ctx, "+ Manage Toolboxes...", false) then
        state.open_manage_toolboxes = true
      end
      ImGui.EndCombo(ctx)
    end
    if state.active_toolbox then ImGui.PopStyleColor(ctx, 2) end

    ImGui.Dummy(ctx, 0, 10)
    draw_section_label("LIBRARY")
    ImGui.Dummy(ctx, 0, 1)

    local function nav(id, label, cnt)
      if draw_sidebar_item(id, label, cnt, state.view == id) then
        state.view = id
        state.selected = {}
        state.last_clicked_idx = nil
      end
    end

    nav("visible",       "Visible",       counts.visible)
    nav("all",           "All Plugins",   counts.all)
    nav("hidden",        "Hidden",        counts.hidden)
    nav("duplicates",    "Duplicates",    counts.duplicates)
    nav("uncategorized", "Uncategorized", counts.uncategorized)

    ImGui.Dummy(ctx, 0, 12)

    -- FOLDERS header + compact "+" button on the right
    draw_section_label("FOLDERS")
    ImGui.SameLine(ctx, bw - 18)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xFFFFFF14)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 5, 0)
    if ImGui.SmallButton(ctx, "+##add_fld") then
      state.new_folder_name = ""
      state.open_new_folder_popup = true
    end
    if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "New Folder") end
    ImGui.PopStyleVar(ctx, 1)
    ImGui.PopStyleColor(ctx, 3)

    ImGui.Dummy(ctx, 0, 1)

    local active_tb = get_toolbox_by_name(state.active_toolbox)
    for idx, fld in ipairs(state.folders) do
      local show_fld = (not active_tb) or (active_tb.folder_set[fld.name] == true)
      if show_fld then
        local fid = "folder:" .. idx
        local cnt = 0
        for _, it in ipairs(fld.items) do
          if state.by_ident[it.ident] then cnt = cnt + 1 end
        end
        if draw_sidebar_item(fid, fld.name, cnt, state.view == fid) then
          state.view = fid
          state.selected = {}
          state.last_clicked_idx = nil
        end
        if ImGui.BeginPopupContextItem(ctx, "fld_ctx_" .. idx) then
          if ImGui.MenuItem(ctx, "Rename Folder...") then
            state.rename_folder_idx = idx
            state.rename_folder_name = fld.name
            state.open_rename_folder_popup = true
          end
          if ImGui.MenuItem(ctx, "Delete Folder") then
            push_undo("Delete Folder (" .. fld.name .. ")")
            table.remove(state.folders, idx)
            if state.view == fid then state.view = "visible" end
            state.dirty = true
            state.status_msg = "Deleted folder: " .. fld.name
          end
          ImGui.EndPopup(ctx)
        end
      end
    end

    ImGui.EndChild(ctx)
  end
  ImGui.PopStyleVar(ctx, 1)
  ImGui.PopStyleColor(ctx, 1)
end

--------------------------------------------------------------------------------
-- Main Panel
--------------------------------------------------------------------------------
local function draw_main_panel()
  local filtered, active_folder, active_tb = get_filtered_plugins()
  local sel_count = count_selected()

  ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, 0x00000000)
  if ImGui.BeginChild(ctx, "MainPanel", 0, -44, 0) then
    -- Top Bar: Search + Segmented Format Filter + Instruments + Tools menu
    ImGui.SetNextItemWidth(ctx, 250)
    local changed, new_search = ImGui.InputTextWithHint(ctx, "##search", "Search plugins or developers...", state.search)
    if changed then state.search = new_search end
    if state.search ~= "" then
      ImGui.SameLine(ctx, 0, 4)
      ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
      if ImGui.Button(ctx, "x##clr_search") then state.search = "" end
      ImGui.PopStyleColor(ctx, 1)
    end

    if active_tb then
      ImGui.SameLine(ctx)
      local sc, sv = ImGui.Checkbox(ctx, "All", state.search_all_override)
      if sc then state.search_all_override = sv end
      if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Search outside active Toolbox") end
    end

    -- Format segmented tabs
    ImGui.SameLine(ctx, 0, 12)
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_ItemSpacing, 2, 6)
    local fmts = IS_MAC and { "ALL", "CLAP", "VST3", "VST2", "AU", "JSFX" } or { "ALL", "CLAP", "VST3", "VST2", "JSFX" }
    for _, f in ipairs(fmts) do
      local is_on = (state.fmt_filter == f)
      ImGui.PushStyleColor(ctx, ImGui.Col_Button,        is_on and C.accent_soft or 0x00000000)
      ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, is_on and 0x4C82F738 or 0xFFFFFF0D)
      ImGui.PushStyleColor(ctx, ImGui.Col_Text,          is_on and 0x9BC0FFFF or C.text_secondary)
      if ImGui.Button(ctx, f == "ALL" and "All" or f) then state.fmt_filter = f end
      ImGui.PopStyleColor(ctx, 3)
      ImGui.SameLine(ctx)
    end
    ImGui.PopStyleVar(ctx, 1)

    -- Instruments toggle pill
    ImGui.Dummy(ctx, 4, 0)
    ImGui.SameLine(ctx)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button,        state.inst_only and 0x10B98126 or 0x00000000)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, state.inst_only and 0x10B9813A or 0xFFFFFF0D)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text,          state.inst_only and 0x6EE7B7FF or C.text_secondary)
    if ImGui.Button(ctx, "Instruments") then state.inst_only = not state.inst_only end
    ImGui.PopStyleColor(ctx, 3)

    -- Right-aligned "Tools" dropdown (keeps cleanup tools neat & out of the way)
    local right_x = ImGui.GetWindowWidth(ctx) - 82
    if right_x > ImGui.GetCursorPosX(ctx) then
      ImGui.SameLine(ctx, right_x)
    else
      ImGui.SameLine(ctx)
    end
    if ImGui.Button(ctx, "Tools  v", 82, 0) then
      ImGui.OpenPopup(ctx, "CleanupToolsPopup")
    end

    if ImGui.BeginPopup(ctx, "CleanupToolsPopup") then
      if ImGui.MenuItem(ctx, "Deduplicate  (CLAP > VST3 > AU)") then
        action_deduplicate()
      end
      if IS_MAC and ImGui.MenuItem(ctx, "Hide Built-in Apple AU") then
        action_hide_apple_au()
      end
      if ImGui.MenuItem(ctx, "Auto-Categorize Visible") then
        action_auto_categorize()
      end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, "Clean Dead / Stale Entries") then
        action_clean_dead()
      end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, "Select All Listed (" .. #filtered .. ")") then
        state.selected = {}
        for _, p in ipairs(filtered) do state.selected[p.ident] = true end
      end
      ImGui.EndPopup(ctx)
    end

    -- Contextual Bulk Bar: ONLY appears when 2+ items are selected (zero clutter normally!)
    if sel_count >= 2 then
      ImGui.Dummy(ctx, 0, 2)
      ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, 0x192335FF)
      if ImGui.BeginChild(ctx, "BulkBar", 0, 36, ImGui.ChildFlags_Border) then
        ImGui.SetCursorPosY(ctx, 7)
        ImGui.SetCursorPosX(ctx, 10)
        ImGui.Text(ctx, sel_count .. " selected")
        ImGui.SameLine(ctx, 0, 14)

        ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.red_soft)
        ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.red_soft_hov)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.red)
        if ImGui.SmallButton(ctx, "Hide (H)") then bulk_set_hidden(true) end
        ImGui.PopStyleColor(ctx, 3)

        ImGui.SameLine(ctx)
        if ImGui.SmallButton(ctx, "Show") then bulk_set_hidden(false) end

        ImGui.SameLine(ctx)
        if ImGui.SmallButton(ctx, "Add to Folder...") then
          ImGui.OpenPopup(ctx, "BulkAddFolderPopup")
        end

        if #state.toolboxes > 0 then
          ImGui.SameLine(ctx)
          if ImGui.SmallButton(ctx, "Pin to Toolbox...") then
            ImGui.OpenPopup(ctx, "BulkAddToolboxPopup")
          end
        end

        if active_folder then
          ImGui.SameLine(ctx)
          if ImGui.SmallButton(ctx, "Remove from " .. active_folder.name) then
            push_undo("Remove from " .. active_folder.name)
            local rem = 0
            for ident in pairs(state.selected) do
              if remove_from_folder(active_folder, ident) then rem = rem + 1 end
            end
            state.selected = {}
            state.status_msg = string.format("Removed %d plugins from %s.", rem, active_folder.name)
          end
        end

        ImGui.SameLine(ctx)
        ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
        if ImGui.SmallButton(ctx, "Clear") then state.selected = {} end
        ImGui.PopStyleColor(ctx, 2)

        if ImGui.BeginPopup(ctx, "BulkAddFolderPopup") then
          for _, fld in ipairs(state.folders) do
            if ImGui.MenuItem(ctx, fld.name) then
              push_undo("Add to " .. fld.name)
              local added = 0
              for ident in pairs(state.selected) do
                local p = state.by_ident[ident]
                if p and add_to_folder(fld, ident, p.fx_type) then added = added + 1 end
              end
              state.status_msg = string.format("Added %d plugins to %s.", added, fld.name)
            end
          end
          ImGui.EndPopup(ctx)
        end

        if ImGui.BeginPopup(ctx, "BulkAddToolboxPopup") then
          for _, tb in ipairs(state.toolboxes) do
            if ImGui.MenuItem(ctx, tb.name) then
              local added = 0
              for ident in pairs(state.selected) do
                if not tb.item_set[ident] then
                  tb.item_set[ident] = true
                  added = added + 1
                end
              end
              save_toolboxes()
              state.status_msg = string.format("Pinned %d plugins to Toolbox '%s'.", added, tb.name)
            end
          end
          ImGui.EndPopup(ctx)
        end

        ImGui.EndChild(ctx)
      end
      ImGui.PopStyleColor(ctx, 1)
    end

    -- Keyboard shortcuts
    if sel_count > 0 and not ImGui.IsAnyItemActive(ctx) then
      if ImGui.IsKeyPressed(ctx, ImGui.Key_H) then
        local any_visible = false
        for ident in pairs(state.selected) do
          if not state.hidden_set[ident] then any_visible = true break end
        end
        bulk_set_hidden(any_visible)
      elseif ImGui.IsKeyPressed(ctx, ImGui.Key_Enter) or ImGui.IsKeyPressed(ctx, ImGui.Key_KeypadEnter) then
        for ident in pairs(state.selected) do
          local p = state.by_ident[ident]
          if p then add_fx_to_selected_tracks(p) end
        end
      end
    end

    ImGui.Dummy(ctx, 0, 4)

    -- Main Plugin Table wrapped in a clean rounded card
    ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_surface)
    if ImGui.BeginChild(ctx, "TableCard", 0, 0, ImGui.ChildFlags_Border) then
      local tflags = ImGui.TableFlags_RowBg | ImGui.TableFlags_ScrollY | ImGui.TableFlags_BordersInnerH | ImGui.TableFlags_SizingStretchProp
      if ImGui.BeginTable(ctx, "FXTable", 6, tflags, 0, 0) then
        ImGui.TableSetupScrollFreeze(ctx, 0, 1)
        ImGui.TableSetupColumn(ctx, "##vis",    ImGui.TableColumnFlags_WidthFixed, 28)
        ImGui.TableSetupColumn(ctx, "##fav",    ImGui.TableColumnFlags_WidthFixed, 26)
        ImGui.TableSetupColumn(ctx, "Plugin",   ImGui.TableColumnFlags_WidthStretch, 1.0)
        ImGui.TableSetupColumn(ctx, "Developer",ImGui.TableColumnFlags_WidthFixed, 155)
        ImGui.TableSetupColumn(ctx, "Format",   ImGui.TableColumnFlags_WidthFixed, 68)
        ImGui.TableSetupColumn(ctx, "Folders",  ImGui.TableColumnFlags_WidthFixed, 150)

        -- Subtle uppercase header row
        if font_small then ImGui.PushFont(ctx, font_small) end
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.TableHeadersRow(ctx)
        ImGui.PopStyleColor(ctx, 1)
        if font_small then ImGui.PopFont(ctx) end

        local fav_fld = nil
        for _, fld in ipairs(state.folders) do
          if fld.name:lower() == "favorites" then fav_fld = fld break end
        end

        for idx, p in ipairs(filtered) do
          local is_hidden = state.hidden_set[p.ident] == true
          local is_sel = state.selected[p.ident] == true
          local is_fav = fav_fld and fav_fld.item_set[p.ident] == true

          ImGui.TableNextRow(ctx, 0, 30)
          if is_sel then
            ImGui.TableSetBgColor(ctx, ImGui.TableBgTarget_RowBg0, C.bg_selected)
          end

          -- Col 1: Status dot
          ImGui.TableNextColumn(ctx)
          if draw_status_dot("##dot_" .. idx, is_hidden) then
            push_undo((is_hidden and "Show " or "Hide ") .. p.name)
            if is_hidden then state.hidden_set[p.ident] = nil else state.hidden_set[p.ident] = true end
            state.dirty = true
          end

          -- Col 2: Vector Star
          ImGui.TableNextColumn(ctx)
          if draw_star_button("##star_" .. idx, is_fav) then
            toggle_favorite(p)
          end

          -- Col 3: Plugin Name (full-row clickable selectable)
          ImGui.TableNextColumn(ctx)
          ImGui.PushStyleColor(ctx, ImGui.Col_Text, is_hidden and C.text_hidden or C.text_primary)
          local sel_flags = ImGui.SelectableFlags_SpanAllColumns | ImGui.SelectableFlags_AllowOverlap | ImGui.SelectableFlags_AllowDoubleClick
          if ImGui.Selectable(ctx, p.name .. "##row_" .. idx, is_sel, sel_flags, 0, 22) then
            if ImGui.IsMouseDoubleClicked(ctx, 0) then
              add_fx_to_selected_tracks(p)
            else
              local mods = ImGui.GetKeyMods(ctx)
              local shift = (mods & ImGui.Mod_Shift) ~= 0
              local ctrl  = (mods & (ImGui.Mod_Ctrl | ImGui.Mod_Super)) ~= 0
              if shift and state.last_clicked_idx then
                local s = math.min(state.last_clicked_idx, idx)
                local e = math.max(state.last_clicked_idx, idx)
                for k = s, e do state.selected[filtered[k].ident] = true end
              elseif ctrl then
                if state.selected[p.ident] then state.selected[p.ident] = nil else state.selected[p.ident] = true end
              else
                state.selected = { [p.ident] = true }
              end
              state.last_clicked_idx = idx
            end
          end
          ImGui.PopStyleColor(ctx, 1)

          if ImGui.BeginPopupContextItem(ctx, "row_ctx_" .. idx) then
            if ImGui.MenuItem(ctx, "Add to Selected Track") then
              add_fx_to_selected_tracks(p)
            end
            ImGui.Separator(ctx)
            if ImGui.MenuItem(ctx, is_hidden and "Show in FX Browser" or "Hide from FX Browser") then
              push_undo((is_hidden and "Show " or "Hide ") .. p.name)
              if is_hidden then state.hidden_set[p.ident] = nil else state.hidden_set[p.ident] = true end
              state.dirty = true
            end
            if ImGui.MenuItem(ctx, is_fav and "Remove from Favorites" or "Add to Favorites") then
              toggle_favorite(p)
            end
            ImGui.Separator(ctx)
            if ImGui.BeginMenu(ctx, "Folders") then
              for _, fld in ipairs(state.folders) do
                local in_f = fld.item_set[p.ident] == true
                if ImGui.MenuItem(ctx, fld.name, nil, in_f) then
                  push_undo("Toggle Folder " .. fld.name)
                  if in_f then remove_from_folder(fld, p.ident) else add_to_folder(fld, p.ident, p.fx_type) end
                end
              end
              ImGui.EndMenu(ctx)
            end
            if #state.toolboxes > 0 and ImGui.BeginMenu(ctx, "Toolboxes") then
              for _, tb in ipairs(state.toolboxes) do
                local in_tb = tb.item_set[p.ident] == true
                if ImGui.MenuItem(ctx, tb.name, nil, in_tb) then
                  if in_tb then tb.item_set[p.ident] = nil else tb.item_set[p.ident] = true end
                  save_toolboxes()
                end
              end
              ImGui.EndMenu(ctx)
            end
            ImGui.EndPopup(ctx)
          end

          -- Col 4: Developer (clean dedicated column)
          ImGui.TableNextColumn(ctx)
          if p.developer ~= "" then
            ImGui.PushStyleColor(ctx, ImGui.Col_Text, is_hidden and C.text_hidden or C.text_secondary)
            ImGui.Text(ctx, p.developer)
            ImGui.PopStyleColor(ctx, 1)
          end

          -- Col 5: Tinted Ghost Format Pill
          ImGui.TableNextColumn(ctx)
          draw_ghost_pill(p.fmt_label, C.badges[p.format] or C.badges.OTHER)

          -- Col 6: Folder chips
          ImGui.TableNextColumn(ctx)
          local pflds = get_plugin_folders(p.ident)
          for fi, fn in ipairs(pflds) do
            if fi > 2 then
              ImGui.SameLine(ctx, 0, 4)
              ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
              ImGui.Text(ctx, "+" .. (#pflds - 2))
              ImGui.PopStyleColor(ctx, 1)
              break
            end
            if fi > 1 then ImGui.SameLine(ctx, 0, 4) end
            draw_folder_chip(fn)
          end
        end

        ImGui.EndTable(ctx)
      end
      ImGui.EndChild(ctx)
    end
    ImGui.PopStyleColor(ctx, 1)

    ImGui.EndChild(ctx)
  end
  ImGui.PopStyleColor(ctx, 1)
end

--------------------------------------------------------------------------------
-- Footer (Clean status + single clear primary CTA)
--------------------------------------------------------------------------------
local function draw_footer()
  ImGui.Dummy(ctx, 0, 4)

  -- Subtle status indicator dot
  local sx, sy = ImGui.GetCursorScreenPos(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local dot_col = state.status_is_warn and C.red or (state.dirty and C.gold or C.green)
  ImGui.DrawList_AddCircleFilled(dl, sx + 5, sy + 11, 3.5, dot_col, 12)
  ImGui.Dummy(ctx, 14, 0)
  ImGui.SameLine(ctx, 0, 4)

  ImGui.PushStyleColor(ctx, ImGui.Col_Text, state.status_is_warn and C.red or C.text_secondary)
  ImGui.Text(ctx, state.status_msg)
  ImGui.PopStyleColor(ctx, 1)

  -- Right-aligned clean button hierarchy: Ghost Undo | Ghost Revert | Secondary Save | Primary Save & Restart
  local btn_w = 402
  ImGui.SameLine(ctx, ImGui.GetWindowWidth(ctx) - btn_w - 14)

  local can_undo = #state.undo_stack > 0
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, can_undo and 0xFFFFFF10 or 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, can_undo and C.text_primary or C.text_muted)
  if ImGui.Button(ctx, "Undo", 66, 0) and can_undo then
    perform_undo()
  end
  if can_undo and ImGui.IsItemHovered(ctx) then
    ImGui.SetTooltip(ctx, "Undo: " .. state.undo_stack[#state.undo_stack].label .. " (Cmd/Ctrl+Z)")
  end
  ImGui.PopStyleColor(ctx, 3)

  ImGui.SameLine(ctx)
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xFFFFFF10)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
  if ImGui.Button(ctx, "Revert", 68, 0) then
    load_all()
    state.status_msg = "Reverted to saved configuration."
    state.status_is_warn = false
  end
  ImGui.PopStyleColor(ctx, 3)

  ImGui.SameLine(ctx)
  if state.dirty then
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.green_btn)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.green_btn_hov)
  else
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.bg_elevated)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.bg_hover)
  end
  if ImGui.Button(ctx, state.dirty and "Save *" or "Save", 96, 0) then
    save_all()
  end
  ImGui.PopStyleColor(ctx, 2)

  ImGui.SameLine(ctx)
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.accent)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.accent_hov)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, C.accent_act)
  if ImGui.Button(ctx, "Save & Restart", 142, 0) then
    save_and_restart_reaper()
  end
  ImGui.PopStyleColor(ctx, 3)
end

--------------------------------------------------------------------------------
-- Modals
--------------------------------------------------------------------------------
local function draw_popups()
  if state.open_new_folder_popup then
    ImGui.OpenPopup(ctx, "New Folder")
    state.open_new_folder_popup = false
  end
  if ImGui.BeginPopupModal(ctx, "New Folder", nil, ImGui.WindowFlags_AlwaysAutoResize) then
    ImGui.Text(ctx, "Folder name")
    ImGui.SetNextItemWidth(ctx, 260)
    local c, v = ImGui.InputText(ctx, "##new_fld", state.new_folder_name)
    if c then state.new_folder_name = v end
    ImGui.Dummy(ctx, 0, 4)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.accent)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.accent_hov)
    if ImGui.Button(ctx, "Create", 125, 0) and trim(state.new_folder_name) ~= "" then
      ensure_folder(trim(state.new_folder_name))
      state.dirty = true
      state.status_msg = "Created folder: " .. trim(state.new_folder_name)
      ImGui.CloseCurrentPopup(ctx)
    end
    ImGui.PopStyleColor(ctx, 2)
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, "Cancel", 125, 0) then
      ImGui.CloseCurrentPopup(ctx)
    end
    ImGui.EndPopup(ctx)
  end

  if state.open_rename_folder_popup then
    ImGui.OpenPopup(ctx, "Rename Folder")
    state.open_rename_folder_popup = false
  end
  if ImGui.BeginPopupModal(ctx, "Rename Folder", nil, ImGui.WindowFlags_AlwaysAutoResize) then
    ImGui.Text(ctx, "New folder name")
    ImGui.SetNextItemWidth(ctx, 260)
    local c, v = ImGui.InputText(ctx, "##ren_fld", state.rename_folder_name)
    if c then state.rename_folder_name = v end
    ImGui.Dummy(ctx, 0, 4)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.accent)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.accent_hov)
    if ImGui.Button(ctx, "Rename", 125, 0) and trim(state.rename_folder_name) ~= "" then
      local fld = state.folders[state.rename_folder_idx]
      if fld then
        local old_name = fld.name
        fld.name = trim(state.rename_folder_name)
        for _, tb in ipairs(state.toolboxes) do
          if tb.folder_set[old_name] then
            tb.folder_set[old_name] = nil
            tb.folder_set[fld.name] = true
          end
        end
        save_toolboxes()
        state.dirty = true
        state.status_msg = "Renamed folder to: " .. fld.name
      end
      ImGui.CloseCurrentPopup(ctx)
    end
    ImGui.PopStyleColor(ctx, 2)
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, "Cancel", 125, 0) then
      ImGui.CloseCurrentPopup(ctx)
    end
    ImGui.EndPopup(ctx)
  end

  if state.open_manage_toolboxes then
    ImGui.OpenPopup(ctx, "Manage Toolboxes")
    state.open_manage_toolboxes = false
  end
  ImGui.SetNextWindowSize(ctx, 540, 400, ImGui.Cond_Appearing)
  if ImGui.BeginPopupModal(ctx, "Manage Toolboxes", nil, 0) then
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
    ImGui.Text(ctx, "Create per-project toolboxes (e.g. Live Mix, Podcast) and pick their folders.")
    ImGui.PopStyleColor(ctx, 1)
    ImGui.Dummy(ctx, 0, 6)

    ImGui.SetNextItemWidth(ctx, 360)
    local tc, tv = ImGui.InputTextWithHint(ctx, "##tb_new", "New toolbox name...", state.tb_new_name)
    if tc then state.tb_new_name = tv end
    ImGui.SameLine(ctx)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.accent)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.accent_hov)
    if ImGui.Button(ctx, "+ Add", 130, 0) and trim(state.tb_new_name) ~= "" then
      local nm = trim(state.tb_new_name)
      if not get_toolbox_by_name(nm) then
        state.toolboxes[#state.toolboxes + 1] = { name = nm, folder_set = {}, item_set = {} }
        state.tb_selected_idx = #state.toolboxes
        state.tb_new_name = ""
        save_toolboxes()
      end
    end
    ImGui.PopStyleColor(ctx, 2)

    ImGui.Dummy(ctx, 0, 6)

    if ImGui.BeginChild(ctx, "TBList", 175, -42, ImGui.ChildFlags_Border) then
      for i, tb in ipairs(state.toolboxes) do
        if draw_sidebar_item("tb_" .. i, tb.name, nil, state.tb_selected_idx == i) then
          state.tb_selected_idx = i
        end
      end
      ImGui.EndChild(ctx)
    end

    ImGui.SameLine(ctx)

    if ImGui.BeginChild(ctx, "TBDetails", 0, -42, ImGui.ChildFlags_Border) then
      local tb = state.toolboxes[state.tb_selected_idx]
      if tb then
        ImGui.Text(ctx, "Included Folders  —  " .. tb.name)
        ImGui.Separator(ctx)
        ImGui.Dummy(ctx, 0, 2)
        for _, fld in ipairs(state.folders) do
          local has = tb.folder_set[fld.name] == true
          local fc, fv = ImGui.Checkbox(ctx, fld.name .. "##tbf_" .. fld.name, has)
          if fc then
            if fv then tb.folder_set[fld.name] = true else tb.folder_set[fld.name] = nil end
            save_toolboxes()
          end
        end
        ImGui.Dummy(ctx, 0, 10)
        local pin_cnt = 0
        for _ in pairs(tb.item_set) do pin_cnt = pin_cnt + 1 end
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.Text(ctx, string.format("Pinned individual plugins: %d (right-click in list)", pin_cnt))
        ImGui.PopStyleColor(ctx, 1)
        ImGui.Dummy(ctx, 0, 8)
        ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.red_soft)
        ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.red_soft_hov)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.red)
        if ImGui.Button(ctx, "Delete Toolbox") then
          if state.active_toolbox == tb.name then set_active_toolbox(nil) end
          table.remove(state.toolboxes, state.tb_selected_idx)
          if state.tb_selected_idx > #state.toolboxes then state.tb_selected_idx = math.max(1, #state.toolboxes) end
          save_toolboxes()
        end
        ImGui.PopStyleColor(ctx, 3)
      else
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.Text(ctx, "Create a toolbox above to get started.")
        ImGui.PopStyleColor(ctx, 1)
      end
      ImGui.EndChild(ctx)
    end

    ImGui.Dummy(ctx, 0, 4)
    if ImGui.Button(ctx, "Done", 100, 0) then
      ImGui.CloseCurrentPopup(ctx)
    end
    ImGui.EndPopup(ctx)
  end
end

local function compute_counts()
  local c = { all = 0, visible = 0, hidden = 0, duplicates = 0, uncategorized = 0 }
  local active_tb = get_toolbox_by_name(state.active_toolbox)
  for _, p in ipairs(state.plugins) do
    if not active_tb or plugin_in_toolbox(p, active_tb) then
      c.all = c.all + 1
      local h = state.hidden_set[p.ident] == true
      if h then c.hidden = c.hidden + 1 else c.visible = c.visible + 1 end
      if (state.dup_keys[p.norm_key] or 0) > 1 then c.duplicates = c.duplicates + 1 end
      if not h and not is_in_any_folder(p.ident) then c.uncategorized = c.uncategorized + 1 end
    end
  end
  return c
end

local function loop()
  push_theme()
  if font_main then ImGui.PushFont(ctx, font_main) end

  ImGui.SetNextWindowSize(ctx, 1140, 700, ImGui.Cond_FirstUseEver)
  local visible, open = ImGui.Begin(ctx, "REAPER FX Organizer", true, ImGui.WindowFlags_NoCollapse)
  if visible then
    if not ImGui.IsAnyItemActive(ctx) then
      local mods = ImGui.GetKeyMods(ctx)
      local cmd_or_ctrl = (mods & (ImGui.Mod_Ctrl | ImGui.Mod_Super)) ~= 0
      if cmd_or_ctrl and ImGui.IsKeyPressed(ctx, ImGui.Key_Z) then
        perform_undo()
      end
    end
    local counts = compute_counts()
    draw_sidebar(counts)
    ImGui.SameLine(ctx, 0, 12)
    draw_main_panel()
    draw_footer()
    draw_popups()
    ImGui.End(ctx)
  end

  if font_main then ImGui.PopFont(ctx) end
  pop_theme()

  if open then
    reaper.defer(loop)
  end
end

reaper.defer(loop)
