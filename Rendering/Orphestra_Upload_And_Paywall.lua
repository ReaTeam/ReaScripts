-- @description Orphestra — Upload Latest Render & Mint Watermarked Paywall Room
-- @author Orphestra
-- @version 1.0.0
-- @changelog Initial release: uploads WAV/AIFF/FLAC/MP3 renders via orphestra-drop.mjs, copies room URL to clipboard, and documents Region/Marker CSV import.
-- @link https://orphestra.io/integrations
-- @provides
--   [main] .
-- @about
--   Zero-click REAPER post-render bridge for Orphestra Drop (https://orphestra.io/cli/orphestra-drop.mjs).
--   Finds the latest rendered WAV/AIFF/FLAC/MP3 in your REAPER project folder (or prompts you to pick one),
--   uploads it via `orphestra-drop.mjs send --daw reaper`, copies the watermarked/paywalled room link
--   to your clipboard, and displays the receipt.
--
--   Requirements: Node.js 18+ and orphestra-drop.mjs saved locally (default: ~/.orphestra/orphestra-drop.mjs).

local EXT_SECTION = "OrphestraDrop"

local function shell_quote(s)
  local str = tostring(s or "")
  if reaper.GetOS():match("Win") then
    return '"' .. str:gsub('"', '\\"') .. '"'
  end
  return "'" .. str:gsub("'", "'\\''") .. "'"
end

local function is_windows()
  return reaper.GetOS():match("Win") ~= nil
end

local function default_cli_path()
  local home = os.getenv("HOME") or os.getenv("USERPROFILE") or "."
  local sep = is_windows() and "\\" or "/"
  return home .. sep .. ".orphestra" .. sep .. "orphestra-drop.mjs"
end

local function find_latest_audio(dir)
  if not dir or dir == "" then return nil end
  local best_file, best_idx = nil, -1
  local i = 0
  while true do
    local f = reaper.EnumerateFiles(dir, i)
    if not f then break end
    local lower = f:lower()
    if lower:match("%.wav$") or lower:match("%.aif+$") or lower:match("%.flac$") or lower:match("%.mp3$") then
      local sep = is_windows() and "\\" or "/"
      best_file = dir .. sep .. f
      best_idx = i
    end
    i = i + 1
  end
  if best_idx >= 0 then return best_file end
  return nil
end

local function copy_to_clipboard(text)
  if reaper.CF_SetClipboard then
    reaper.CF_SetClipboard(text)
    return true
  end
  if is_windows() then
    local p = io.popen("clip", "w")
    if p then p:write(text); p:close(); return true end
  else
    local cmd = reaper.GetOS():match("OSX") and "pbcopy" or "xclip -selection clipboard"
    local p = io.popen(cmd, "w")
    if p then p:write(text); p:close(); return true end
  end
  return false
end

local function extract_json_string(json, key)
  local pattern = '"' .. key .. '"%s*:%s*"([^"]-)"'
  return json:match(pattern)
end

local function main()
  local proj_path = reaper.GetProjectPath("")
  local default_file = find_latest_audio(proj_path) or ""

  local saved_studio = reaper.GetExtState(EXT_SECTION, "studio")
  if saved_studio == "" then saved_studio = "My Studio" end
  local saved_price = reaper.GetExtState(EXT_SECTION, "price")
  if saved_price == "" then saved_price = "350" end
  local saved_cli = reaper.GetExtState(EXT_SECTION, "cli_path")
  if saved_cli == "" then saved_cli = default_cli_path() end
  local saved_key = reaper.GetExtState(EXT_SECTION, "api_key")

  local retval, chosen_file = reaper.GetUserFileNameForRead(default_file, "Select rendered bounce for Orphestra", "")
  if not retval or chosen_file == "" then return end

  local ok, inputs = reaper.GetUserInputs(
    "Orphestra — Send Bounce",
    4,
    "Studio Name,Client / Recipient,Invoice Price USD (0 = free promo),Pass Fee to Client (yes/no)",
    saved_studio .. ",Client Artist," .. saved_price .. ",yes"
  )
  if not ok then return end

  local studio, client, price_str, pass_fee_str = inputs:match("([^,]*),([^,]*),([^,]*),([^,]*)")
  studio = (studio or saved_studio):match("^%s*(.-)%s*$")
  client = (client or "Client Artist"):match("^%s*(.-)%s*$")
  local price = tonumber(price_str) or 350
  local pass_fee = (pass_fee_str or "yes"):lower():match("^y") ~= nil

  reaper.SetExtState(EXT_SECTION, "studio", studio, true)
  reaper.SetExtState(EXT_SECTION, "price", tostring(price), true)
  reaper.SetExtState(EXT_SECTION, "cli_path", saved_cli, true)

  if not reaper.file_exists(saved_cli) then
    reaper.ShowMessageBox(
      "orphestra-drop.mjs not found at:\n" .. saved_cli ..
      "\n\nInstall it in one line:\nmkdir -p ~/.orphestra && curl -fsSL https://orphestra.io/cli/orphestra-drop.mjs -o ~/.orphestra/orphestra-drop.mjs",
      "Orphestra Setup Needed",
      0
    )
    return
  end

  local args = {
    "node",
    shell_quote(saved_cli),
    "send",
    shell_quote(chosen_file),
    "--daw", "reaper",
    "--studio", shell_quote(studio),
    "--client", shell_quote(client),
    "--price", tostring(price),
    "--json",
  }
  if pass_fee then table.insert(args, "--pass-fee") end
  if saved_key ~= "" then
    table.insert(args, "--key")
    table.insert(args, shell_quote(saved_key))
  end

  local cmd = table.concat(args, " ")
  local exec_res = reaper.ExecProcess(cmd, 60000)
  if not exec_res or exec_res == "" then
    reaper.ShowMessageBox("Orphestra upload returned no output. Check that Node.js 18+ is on PATH.", "Orphestra Upload Failed", 0)
    return
  end

  local exit_code, body = exec_res:match("^(%-?%d+)\n(.*)$")
  if exit_code ~= "0" then
    reaper.ShowMessageBox("Upload failed (exit " .. tostring(exit_code) .. "):\n\n" .. tostring(body or exec_res):sub(1, 500), "Orphestra Upload Failed", 0)
    return
  end

  local share_url = extract_json_string(body, "shareUrl") or ""
  local token = extract_json_string(body, "gsw2Token") or ""
  if share_url == "" then
    reaper.ShowMessageBox("Unexpected response:\n" .. body:sub(1, 500), "Orphestra", 0)
    return
  end

  copy_to_clipboard(share_url)
  reaper.ShowMessageBox(
    "Watermarked room live (" .. token .. ")!\n\nClient link (copied to clipboard):\n" .. share_url ..
    "\n\nTip: Export client notes back into REAPER via View -> Region/Marker Manager -> Import regions/markers (.csv).",
    "Orphestra Room Ready",
    0
  )
end

main()
