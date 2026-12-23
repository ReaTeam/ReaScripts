-- @description quantize selected items
-- @author 7ewd
-- @version 3.1
-- @about
--   # quantize selected items
--
--   Moves the edges of items that are already split into single notes or syllables to the nearest grid lines.
--
--   - The edge shared by two neighbouring items moves as one, so no gaps or extra overlaps appear.
--   - Crossfades made when splitting keep their length.
--   - Items are time-stretched to their new length, keeping their pitch.
--   - When several edges fall on the same grid line, the closest one takes it and the others go to a finer grid (1/2, 1/4, ...).
--   - Each track is handled separately.
--
--   Settings such as `STRENGTH` and `STRETCH` are at the top of the file. The grid's swing setting is ignored. Messages are in Japanese. SWS is not required.
--
--   ## 日本語
--
--   一音ずつ分割したメディアアイテムの境界を、一番近いグリッド線に合わせます。
--
--   - 隣り合うアイテムの境界は1つの境界として動かすので、隙間や余計な重なりができません
--   - 分割時のクロスフェード（重なり）は長さを保ちます
--   - 中身は新しい長さに合わせてタイムストレッチします（音程は維持）
--   - 複数の境界が同じグリッド線に集まる短い音は、一番近い境界だけをその線に置き、残りは 1/2, 1/4 ... と細かくしたグリッドに置きます
--   - トラックごとに処理します
--
--   `STRENGTH` や `STRETCH` などの設定はファイルの先頭にあります。グリッドのスウィング設定は反映されません。SWS拡張は不要です。

---------------------------------------------------------------------
-- 設定
---------------------------------------------------------------------
local STRENGTH         = 1.0   -- クオンタイズ強度 0.0〜1.0（1.0 = 完全にグリッドへ）
local STRETCH          = true  -- true : 新しい長さに合わせて中身をタイムストレッチする
                               -- false: 中身の速さは変えず、長さだけ変える
local JOIN_GAP         = 0.03  -- この秒数以下の隙間は、つながった音とみなして閉じる
local SHOW_SETTINGS_UI = false -- true: 実行時に強度を入力するダイアログを表示

---------------------------------------------------------------------

local proj = 0
local EPS = 1e-6
local MAX_SUBDIVISION = 64

-- 位置 qn（四分音符単位）を挟む前後のグリッド線を返す
local function grid_lines_around(qn, grid)
  local _, m_start, m_end = reaper.TimeMap_QNToMeasures(proj, qn)
  if grid.measure then return m_start, m_end end

  local lower = m_start + math.floor((qn - m_start) / grid.qn) * grid.qn
  -- 小節頭は必ずグリッド線になる。グリッドが小節を割り切れない場合や、
  -- 1小節より広い場合（1/8拍子で1/4グリッドなど）も、次の小節頭で止める
  return lower, math.min(lower + grid.qn, m_end)
end

-- 一番近いグリッド線。div を指定すると、グリッドを div 等分した線に合わせる
local function closest_line(qn, grid, div)
  local lower, upper = grid_lines_around(qn, grid)
  local step = (upper - lower) / (div or 1)
  return lower + math.floor((qn - lower) / step + 0.5) * step
end

-- points[first..last] を、left と right の間の細かいグリッドに順番を保って置く
local function place_between(points, first, last, left, right, grid)
  local div = 2
  while div <= MAX_SUBDIVISION do
    local prev, ok = left, true
    for i = first, last do
      local target = closest_line(points[i].qn, grid, div)
      if target <= prev + EPS or target >= right - EPS then
        ok = false
        break
      end
      points[i].target = target
      prev = target
    end
    if ok then return end
    div = div * 2
  end
  -- 細かくしても分けられないほど近い場合は、元の位置のまま
  for i = first, last do points[i].target = points[i].qn end
end

-- 時間順の境界リストに、移動先（target）を割り当てる
local function assign_targets(points, grid)
  -- 同じ線に集まった境界のうち、一番近いものだけをその線に固定
  local i = 1
  while i <= #points do
    local line = closest_line(points[i].qn, grid)
    local best, j = i, i
    while j < #points and math.abs(closest_line(points[j + 1].qn, grid) - line) < EPS do
      j = j + 1
      if math.abs(points[j].qn - line) < math.abs(points[best].qn - line) then best = j end
    end
    points[best].target = line
    i = j + 1
  end

  -- 残りを、固定した境界の間に置く
  i = 1
  while i <= #points do
    if points[i].target then
      i = i + 1
    else
      local j = i
      while j < #points and not points[j + 1].target do j = j + 1 end
      local left  = points[i - 1] and points[i - 1].target or -math.huge
      local right = points[j + 1] and points[j + 1].target or math.huge
      place_between(points, i, j, left, right, grid)
      i = j + 1
    end
  end
end

-- 1トラック分のアイテム（notes）をクオンタイズする
local function quantize_track(notes, grid, strength)
  table.sort(notes, function(a, b) return a.pos < b.pos end)

  local raw = {}
  local function add_point(t)
    local p = { time = t, qn = reaper.TimeMap2_timeToQN(proj, t) }
    raw[#raw + 1] = p
    return p
  end

  for _, n in ipairs(notes) do n.start_point = add_point(n.pos) end

  for i, n in ipairs(notes) do
    local nxt = notes[i + 1]
    n.overlap = 0
    if nxt then
      local overlap = n.stop - nxt.pos
      local joined
      if overlap >= 0 then
        -- 分割時のクロスフェード程度の重なりなら、つながった音とみなす
        joined = overlap <= math.min(n.len, nxt.len) * 0.5
      else
        local end_line = closest_line(reaper.TimeMap2_timeToQN(proj, n.stop), grid)
        local next_line = closest_line(nxt.start_point.qn, grid)
        joined = -overlap <= JOIN_GAP or math.abs(end_line - next_line) < EPS
      end
      if joined then
        n.end_point = nxt.start_point
        n.overlap = math.max(0, overlap)
      end
    end
    if not n.end_point then n.end_point = add_point(n.stop) end
  end

  -- 時間順に並べ、同じ時間の境界は1つにまとめる
  table.sort(raw, function(a, b) return a.time < b.time end)
  local points = {}
  for _, p in ipairs(raw) do
    local last = points[#points]
    if last and p.time - last.time < EPS then
      p.same_as = last
    else
      points[#points + 1] = p
    end
  end

  assign_targets(points, grid)
  for _, p in ipairs(points) do
    local target_time = reaper.TimeMap2_QNToTime(proj, p.target)
    p.new_time = p.time + (target_time - p.time) * strength
  end

  for _, n in ipairs(notes) do
    local s = n.start_point.same_as or n.start_point
    local e = n.end_point.same_as or n.end_point
    local new_len = e.new_time + n.overlap - s.new_time

    if new_len > EPS then
      if STRETCH and math.abs(new_len - n.len) > EPS then
        for i = 0, reaper.CountTakes(n.item) - 1 do
          local take = reaper.GetTake(n.item, i)
          if take then -- 空のテイクは nil
            local rate = reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
            reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", 1) -- 音程を維持
            reaper.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE", rate * n.len / new_len)
          end
        end
      end
      reaper.SetMediaItemInfo_Value(n.item, "D_POSITION", s.new_time)
      reaper.SetMediaItemInfo_Value(n.item, "D_LENGTH", new_len)
    end
  end
end

local function main()
  local count = reaper.CountSelectedMediaItems(proj)
  if count == 0 then
    reaper.MB("メディアアイテムが選択されていません。", "Quantize to grid", 0)
    return
  end

  local strength = STRENGTH
  if SHOW_SETTINGS_UI then
    local ok, input = reaper.GetUserInputs("Quantize to grid", 1,
      "強度 (0-100%):", tostring(math.floor(STRENGTH * 100 + 0.5)))
    if not ok then return end
    local v = tonumber(input)
    if not v then return end
    strength = v / 100
  end
  strength = math.max(0, math.min(1, strength))

  -- グリッド幅（全音符単位）→ 四分音符単位に変換。swing_mode 3 は「小節」グリッド
  local _, division, swing_mode = reaper.GetSetProjectGrid(proj, false)
  local grid = { qn = division * 4, measure = swing_mode == 3 }
  if grid.qn <= 0 and not grid.measure then return end

  -- 選択アイテムをトラックごとにまとめる
  local tracks, by_track = {}, {}
  for i = 0, count - 1 do
    local item = reaper.GetSelectedMediaItem(proj, i)
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
    if len > EPS then
      local track = reaper.GetMediaItem_Track(item)
      if not by_track[track] then
        by_track[track] = {}
        tracks[#tracks + 1] = by_track[track]
      end
      local notes = by_track[track]
      notes[#notes + 1] = { item = item, pos = pos, len = len, stop = pos + len }
    end
  end

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  for _, notes in ipairs(tracks) do
    quantize_track(notes, grid, strength)
  end

  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Quantize split notes to grid", 4) -- 4 = UNDO_STATE_ITEMS
end

main()
