-- @description auto sentence mixing
-- @author 7ewd
-- @version 1.1
-- @about
--   # auto sentence mixing
--
--   Splits dialogue items into single syllables and lines them up on the grid.
--
--   1. Place each dialogue item on the grid line where it should start.
--   2. Select only the dialogue items and run the script. Several can be selected; do not select the song.
--
--   - Silence at both ends and breaths after the last word are removed.
--   - The start of each sound is detected, and the item is split there. No AI or speech recognition is used.
--   - Each sound gets a number of grid steps based on its length and is time-stretched to fill them, keeping its pitch.
--   - Long silences inside a line are shortened. The last sound keeps its natural length.
--
--   Settings such as `SPEED` and `DETAIL` are at the top of the file. The grid's swing setting is ignored. Messages are in Japanese. SWS is not required.
--
--   ## 日本語
--
--   選択した台詞アイテムを一音ずつ自動で分割し、グリッドに乗せて並べます。
--
--   1. 台詞のアイテムを、開始したいグリッド線に置く
--   2. 台詞のアイテムだけを選択して実行する（複数選択可。曲のアイテムは選択しない）
--
--   - 先頭と末尾の無音、語尾のあとの息を取り除きます
--   - 音の立ち上がりを検出して一音ずつ分割します。AIや音声認識は使いません
--   - 各音に長さに応じたマス数を割り当て、音程を保ったままタイムストレッチして並べます
--   - 文の途中の長い無音は短く詰めます。語尾は自然な長さのまま残します
--
--   `SPEED` や `DETAIL` などの設定はファイルの先頭にあります。グリッドのスウィング設定は反映されません。SWS拡張は不要です。

---------------------------------------------------------------------
-- 設定
---------------------------------------------------------------------
local SPEED       = 1.44  -- 早口の度合い。大きいほど1音のマス数が減って詰まる（1.0〜2.0）
                          -- 音の長さがこのマス数を超えるごとに、1マスずつ増やす
local DETAIL      = 1.0   -- 分割の細かさ。大きいほど細かく分かれる（0.5〜2.0）
local GRID_DIVIDE = 0     -- グリッド1マスを何等分して使うか。0 = 自動（粗すぎるときだけ細かくする）
local PAUSE_SHRINK = 3    -- 文の途中の無音を何分の1に詰めるか
local FADE        = 0.01  -- 各アイテムのフェード（秒）
local USE_SOLOIST = true  -- ピッチシフト方式を élastique Soloist（声向き）にする

---------------------------------------------------------------------
-- 検出用の定数
---------------------------------------------------------------------
local SR, HOP, WIN, FFT_N, BANDS = 16000, 80, 400, 512, 32
local FRAME = HOP / SR            -- 1フレーム = 5ms
local SPAN = 8                    -- 前後何フレームを比べて「変化」とみなすか
local FLOOR_DB = 50               -- 最大音量からこれより下は無視
local GATE_DB, QUIET_DB, BREATH_DB, ONSET_DB = -38, -30, -28, -18
local HEAD_SPAN = 16             -- 声の出だしとみなす範囲（フレーム）
local MIN_SILENCE = 20            -- これ以上（フレーム）続く無音で区切る
local MIN_NOTE = 0.055            -- 1音の最短（秒）
local TYPICAL_NOTE = 0.2          -- 1音の標準的な長さ（秒）
local LOUD_DROP_DB = 10          -- その音の最大からここまで下がったら、強く鳴り終わったとみなす
local FADE_OUT = 0.15            -- 鳴り終わってから次の音までがこれより長ければ、余韻とみなす（秒）
local MAX_RATE = 2.2             -- これより速い再生にはせず、音の後ろを切る
local MAX_ITEM_LENGTH = 120       -- これより長いアイテムは処理しない（秒）

local EPS = 1e-6
local proj = 0

---------------------------------------------------------------------
-- 音声の読み込みとスペクトル
---------------------------------------------------------------------

-- アイテムの音声を 16kHz モノラルで読む（時間はアイテム先頭が 0）
local function read_audio(take, length)
  local source = reaper.GetMediaItemTake_Source(take)
  local channels = math.max(1, math.min(2, reaper.GetMediaSourceNumChannels(source)))
  local accessor = reaper.CreateTakeAudioAccessor(take)
  if not accessor then return nil end

  local samples, total, block = {}, math.floor(length * SR), 8192
  local buffer = reaper.new_array(block * channels)
  local pos = 0
  while pos < total do
    buffer.clear()
    local got = reaper.GetAudioAccessorSamples(accessor, SR, channels, pos / SR, block, buffer)
    if got < 0 then
      reaper.DestroyAudioAccessor(accessor)
      return nil
    end
    local data = buffer.table()
    for i = 1, math.min(block, total - pos) do
      local v = data[(i - 1) * channels + 1]
      if channels == 2 then v = (v + data[(i - 1) * channels + 2]) * 0.5 end
      samples[pos + i] = v
    end
    pos = pos + block
  end
  reaper.DestroyAudioAccessor(accessor)
  return samples
end

local cos_table, sin_table, bit_reverse, window = {}, {}, {}, {}
for i = 0, FFT_N / 2 - 1 do
  cos_table[i] = math.cos(2 * math.pi * i / FFT_N)
  sin_table[i] = -math.sin(2 * math.pi * i / FFT_N)
end
do
  local bits = math.floor(math.log(FFT_N) / math.log(2) + 0.5)
  for i = 0, FFT_N - 1 do
    local r, x = 0, i
    for _ = 1, bits do
      r = r * 2 + x % 2
      x = math.floor(x / 2)
    end
    bit_reverse[i] = r
  end
  for i = 0, WIN - 1 do window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (WIN - 1)) end
end

local function fft(re, im)
  for i = 0, FFT_N - 1 do
    local j = bit_reverse[i]
    if j > i then
      re[i], re[j] = re[j], re[i]
      im[i], im[j] = im[j], im[i]
    end
  end
  local size = 2
  while size <= FFT_N do
    local half, step = size / 2, FFT_N / size
    for k = 0, half - 1 do
      local wr, wi = cos_table[k * step], sin_table[k * step]
      for a = k, FFT_N - 1, size do
        local b = a + half
        local br, bi = re[b], im[b]
        local tr, ti = br * wr - bi * wi, br * wi + bi * wr
        local ar, ai = re[a], im[a]
        re[b], im[b] = ar - tr, ai - ti
        re[a], im[a] = ar + tr, ai + ti
      end
    end
    size = size * 2
  end
end

-- 人の聞こえ方に近い幅で区切った周波数帯（メルフィルター）
local mel_filters = {}
do
  local function to_mel(f) return 2595 * math.log(1 + f / 700) / math.log(10) end
  local function to_hz(m) return 700 * (10 ^ (m / 2595) - 1) end
  local lo, hi = to_mel(80), to_mel(7800)
  local edges = {}
  for i = 0, BANDS + 1 do edges[i] = to_hz(lo + (hi - lo) * i / (BANDS + 1)) end
  for b = 1, BANDS do
    local left, center, right = edges[b - 1], edges[b], edges[b + 1]
    local filter = {}
    for bin = 0, FFT_N / 2 do
      local f = bin * SR / FFT_N
      local w = math.min((f - left) / (center - left), (right - f) / (right - center))
      if w > 0 then filter[#filter + 1] = { bin, w } end
    end
    mel_filters[b] = filter
  end
end

local function to_db(x) return 10 * math.log(x + 1e-10) / math.log(10) end

-- 各フレームの帯域別の音量（dB）と、全体の音量（最大を 0 とした dB）を返す
local function analyze(samples)
  local count = math.floor(#samples / HOP)
  local bands, level = {}, {}
  local re, im = {}, {}
  local top_band, top_level = -math.huge, -math.huge

  local function store(frame, power)
    local row, sum = {}, 0
    for b = 1, BANDS do
      local v = 0
      for _, f in ipairs(mel_filters[b]) do v = v + power[f[1]] * f[2] end
      sum = sum + v
      row[b] = to_db(v)
      if row[b] > top_band then top_band = row[b] end
    end
    bands[frame] = row
    level[frame] = to_db(sum)
    if level[frame] > top_level then top_level = level[frame] end
  end

  -- 1回のFFTで2フレームずつ計算する
  for frame = 1, count, 2 do
    local start_a = (frame - 1) * HOP - WIN / 2
    local start_b = start_a + HOP
    for i = 0, WIN - 1 do
      re[i] = (samples[start_a + i + 1] or 0) * window[i]
      im[i] = (samples[start_b + i + 1] or 0) * window[i]
    end
    for i = WIN, FFT_N - 1 do re[i], im[i] = 0, 0 end
    fft(re, im)
    local power_a, power_b = {}, {}
    for k = 0, FFT_N / 2 do
      local m = (FFT_N - k) % FFT_N
      local ar, ai = (re[k] + re[m]) / 2, (im[k] - im[m]) / 2
      local br, bi = (im[k] + im[m]) / 2, (re[m] - re[k]) / 2
      power_a[k] = ar * ar + ai * ai
      power_b[k] = br * br + bi * bi
    end
    store(frame, power_a)
    if frame + 1 <= count then store(frame + 1, power_b) end
  end

  for i = 1, count do
    level[i] = level[i] - top_level
    for b = 1, BANDS do bands[i][b] = math.max(bands[i][b] - top_band + FLOOR_DB, 0) end
  end
  return bands, level, count
end

---------------------------------------------------------------------
-- 一音ずつの検出
---------------------------------------------------------------------

-- 直前と直後を比べて、音がどれだけ「立ち上がった」かを返す
local function rise_curve(bands, count)
  local rise = {}
  for i = 1, count do rise[i] = 0 end
  for b = 1, BANDS do
    local sum = { [0] = 0 }
    local function value(i) return bands[math.max(1, math.min(count, i))][b] end
    for i = 1, count + 2 * SPAN do sum[i] = sum[i - 1] + value(i - SPAN) end
    for i = 1, count do
      local before = sum[i + SPAN - 1] - sum[i - 1]
      local after = sum[i + 2 * SPAN - 1] - sum[i + SPAN - 1]
      if after > before then rise[i] = rise[i] + (after - before) / SPAN / BANDS end
    end
  end
  return rise
end

-- 声が続いている区間を返す。息のような小さな音だけの区間は除く
local function find_regions(level, count)
  local regions = {}
  local i = 1
  while i <= count do
    if level[i] > GATE_DB then
      local j = i
      while j <= count and level[j] > GATE_DB do j = j + 1 end
      local last = regions[#regions]
      if last and i - last.stop < MIN_SILENCE then
        last.stop = j
      else
        regions[#regions + 1] = { start = i, stop = j }
      end
      i = j
    else
      i = i + 1
    end
  end

  local result = {}
  for _, r in ipairs(regions) do
    local peak = -math.huge
    for k = r.start, r.stop - 1 do peak = math.max(peak, level[k]) end
    if peak > BREATH_DB and r.stop - r.start >= 6 then result[#result + 1] = r end
  end
  return result
end

-- 区間の中の分割点（フレーム番号）を返す。
-- 立ち上がりの強さと、1音としての自然な長さの両方が良くなる組み合わせを選ぶ
local function split_region(region, rise, level, count)
  local candidates = {}
  local head
  for i = math.max(region.start - 4, 2), math.min(region.stop, count) - 1 do
    if rise[i] >= rise[i - 1] and rise[i] > rise[i + 1] and rise[i] > 1
      and level[math.min(i + 4, count)] > GATE_DB then
      candidates[#candidates + 1] = i
      if i <= region.start + HEAD_SPAN and (not head or rise[i] > rise[head]) then head = i end
    end
  end
  head = head or region.start

  -- 出だしの子音が欠けないよう、十分な音量になった時点まで開始を早める
  local first = head
  for i = region.start, head do
    if level[i] > ONSET_DB then
      first = i
      break
    end
  end

  local points = { first }
  for _, i in ipairs(candidates) do
    if i > head then points[#points + 1] = i end
  end
  points[#points + 1] = region.stop

  local last = #points
  local typical = TYPICAL_NOTE / DETAIL
  local best, prev = { 0 }, {}
  for j = 2, last do
    best[j] = -math.huge
    for i = 1, j - 1 do
      local length = (points[j] - points[i]) * FRAME
      if length >= MIN_NOTE or (i == 1 and j == last) then
        local odd = math.log(math.max(length, 0.01) / typical) / 0.6
        local score = best[i] - 1.5 * odd * odd + (j < last and rise[points[j]] or 0)
        if score > best[j] then best[j], prev[j] = score, i end
      end
    end
  end

  local starts, j = {}, last
  while j > 1 do
    j = prev[j]
    table.insert(starts, 1, points[j])
  end
  return starts
end

-- 音が強く鳴っている長さ（秒）。最大音量から大きく下がったところまで
local function loud_length(level, from, stop)
  local count = stop - from
  local peak = from
  -- 後半には次の音の立ち上がりが混ざるので、前のほうだけで最大を探す
  for k = from, from + math.max(4, math.floor(count * 0.6)) - 1 do
    if k < stop and level[k] > level[peak] then peak = k end
  end
  local quiet = 0
  for k = peak, stop - 1 do
    quiet = level[k] < level[peak] - LOUD_DROP_DB and quiet + 1 or 0
    if quiet >= 3 then return (k - quiet + 1 - from) * FRAME end
  end
  return count * FRAME
end

-- 音のリストを返す。
-- start: 開始, full: 次の音まで（文末は声の終わりまで）の長さ, voiced: 声が出ている長さ,
-- weight: マス数を決めるための「聞こえる長さ」, rest: 後ろの無音
local function detect_notes(samples)
  local bands, level, count = analyze(samples)
  if count < 2 * SPAN then return {} end
  local rise = rise_curve(bands, count)

  local notes = {}
  for _, region in ipairs(find_regions(level, count)) do
    for k, frame in ipairs(split_region(region, rise, level, count)) do
      notes[#notes + 1] = { frame = frame, region = region, first = k == 1 }
    end
  end

  for i, n in ipairs(notes) do
    local nxt = notes[i + 1]
    local stop = nxt and nxt.frame or n.region.stop

    -- 60ms 以上静かなまま続いたら、そこで声が終わったとみなす
    local voiced_stop, quiet = stop, 0
    for k = n.frame + 4, stop - 1 do
      quiet = level[k] < QUIET_DB and quiet + 1 or 0
      if quiet * FRAME >= 0.06 then
        voiced_stop = k - quiet + 1
        break
      end
    end

    n.start = (n.frame - 1) * FRAME
    n.full = (stop - n.frame) * FRAME
    n.voiced = nxt and (voiced_stop - n.frame) * FRAME or n.full

    -- 「パー」「せい」などは次の子音の前で一瞬止まるので、鳴っている長さと次の音までの長さを平均する。
    -- 弱く長く消えていく音は、余韻を数えない
    local loud = loud_length(level, n.frame, stop)
    n.weight = n.full - loud > FADE_OUT and loud or (loud + n.full) / 2
    n.rest = nxt and nxt.region ~= n.region and (nxt.region.start - n.region.stop) * FRAME or 0
  end
  return notes
end

---------------------------------------------------------------------
-- グリッドへの割り当て
---------------------------------------------------------------------

-- 位置 qn（四分音符単位）を挟む前後のグリッド線を返す。小節頭は必ずグリッド線になる
local function grid_lines_around(qn, grid)
  local _, m_start, m_end = reaper.TimeMap_QNToMeasures(proj, qn)
  if grid.measure then return m_start, m_end end
  local lower = m_start + math.floor((qn - m_start) / grid.qn) * grid.qn
  return lower, math.min(lower + grid.qn, m_end)
end

local function closest_line(qn, grid)
  local lower, upper = grid_lines_around(qn, grid)
  return qn - lower < upper - qn and lower or upper
end

-- 開始線から n マス進んだ時間（秒）を返す関数を作る
local function make_ruler(start_qn, grid, divide)
  local lines = { [0] = start_qn }
  return function(n)
    for i = #lines + 1, n do
      local from = lines[i - 1]
      local lower, upper = grid_lines_around(from + EPS, grid)
      local step = (upper - lower) / divide
      lines[i] = lower + (math.floor((from + EPS - lower) / step) + 1) * step
    end
    return reaper.TimeMap2_QNToTime(proj, lines[n])
  end
end

local function round(x) return math.floor(x + 0.5) end

-- 各音の新しい位置・長さ・再生速度を決める。speed を上げるほど短く詰まる
local function plan_notes(notes, ruler, speed)
  local at = 0
  for i, n in ipairs(notes) do
    local unit = ruler(at + 1) - ruler(at)
    n.new_pos = ruler(at)
    if i == #notes then
      n.ratio, n.new_len = 1, n.full -- 語尾は自然な長さのまま
    else
      local units = 1 + math.floor(n.weight / (unit * speed) + EPS)
      local rest = round(n.rest / (unit * PAUSE_SHRINK))
      local voiced_len = ruler(at + units) - n.new_pos
      n.ratio = math.max(0.5, math.min(MAX_RATE, n.voiced / voiced_len))
      n.new_len = math.min(ruler(at + units + rest) - n.new_pos, n.full / n.ratio)
      at = at + units + rest
    end
  end
  local last = notes[#notes]
  return last.new_pos + last.new_len
end

local function plan(notes, item_pos, limit)
  local _, division, swing_mode = reaper.GetSetProjectGrid(proj, false)
  local grid = { qn = division * 4, measure = swing_mode == 3 }
  local start_qn = closest_line(reaper.TimeMap2_timeToQN(proj, item_pos), grid)

  local divide = GRID_DIVIDE
  if divide < 1 then
    -- 1マスが1音よりずっと長いと間延びするので、半分ずつ細かくする
    local lengths = {}
    for _, n in ipairs(notes) do lengths[#lengths + 1] = n.voiced end
    table.sort(lengths)
    local typical = lengths[math.floor((#lengths + 1) / 2)]
    local ruler = make_ruler(start_qn, grid, 1)
    local unit = ruler(1) - ruler(0)
    divide = 1
    while typical / (unit / divide) < 0.65 and divide < 64 do divide = divide * 2 end
  end

  local ruler = make_ruler(start_qn, grid, divide)
  local speed = SPEED
  local stop = plan_notes(notes, ruler, speed)
  -- 同じトラックの次のアイテムにぶつかるなら、少しずつ詰める
  while limit and stop > limit + EPS and speed < 3 do
    speed = speed + 0.1
    stop = plan_notes(notes, ruler, speed)
  end
  return not limit or stop <= limit + EPS
end

---------------------------------------------------------------------
-- アイテムの分割と配置
---------------------------------------------------------------------

-- élastique Soloist の番号を探す（REAPERのバージョンで変わるため名前で探す）
local function find_soloist_mode()
  local found
  for mode = 0, 63 do
    local ok, name = reaper.EnumPitchShiftModes(mode)
    if not ok then break end
    if name and name:lower():find("soloist", 1, true) then found = mode end
  end
  return found and found * 65536
end

local function apply(item, notes, pitch_mode)
  local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local track = reaper.GetMediaItem_Track(item)

  local original = {}
  for i = 0, reaper.CountTakes(item) - 1 do
    local take = reaper.GetTake(item, i)
    if take then
      original[i] = {
        offset = reaper.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS"),
        rate = reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE"),
      }
    end
  end

  -- 先に全部分割する（後ろから切ると、手前の位置がずれない）
  local pieces = {}
  for i = #notes, 1, -1 do
    if notes[i].start > EPS then
      pieces[i] = reaper.SplitMediaItem(item, pos + notes[i].start)
    elseif i == 1 then
      pieces[i] = item
    end
  end
  if pieces[1] and pieces[1] ~= item then reaper.DeleteTrackMediaItem(track, item) end

  for i, n in ipairs(notes) do
    local piece = pieces[i]
    if piece then
      for t, info in pairs(original) do
        local take = reaper.GetTake(piece, t)
        if take then
          reaper.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", info.offset + n.start * info.rate)
          reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", 1)
          reaper.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE", info.rate * n.ratio)
          if pitch_mode then
            reaper.SetMediaItemTakeInfo_Value(take, "I_PITCHMODE", pitch_mode)
          end
        end
      end
      reaper.SetMediaItemInfo_Value(piece, "D_POSITION", n.new_pos)
      reaper.SetMediaItemInfo_Value(piece, "D_LENGTH", n.new_len)
      reaper.SetMediaItemInfo_Value(piece, "D_FADEINLEN_AUTO", -1)
      reaper.SetMediaItemInfo_Value(piece, "D_FADEOUTLEN_AUTO", -1)
      reaper.SetMediaItemInfo_Value(piece, "D_FADEINLEN", i == 1 and 0 or FADE)
      reaper.SetMediaItemInfo_Value(piece, "D_FADEOUTLEN", FADE)
      reaper.SetMediaItemSelected(piece, true)
    end
  end
end

-- 同じトラックで、このアイテムより後ろにある一番近いアイテムの開始位置
local function next_item_start(item)
  local track = reaper.GetMediaItem_Track(item)
  local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local nearest
  for i = 0, reaper.CountTrackMediaItems(track) - 1 do
    local other = reaper.GetMediaItemInfo_Value(reaper.GetTrackMediaItem(track, i), "D_POSITION")
    if other > pos + EPS and (not nearest or other < nearest) then nearest = other end
  end
  return nearest
end

local function main()
  local items = {}
  for i = 0, reaper.CountSelectedMediaItems(proj) - 1 do
    items[#items + 1] = reaper.GetSelectedMediaItem(proj, i)
  end
  if #items == 0 then
    reaper.MB("台詞のアイテムを選択してから実行してください。", "Auto split dialogue", 0)
    return
  end

  -- 先に全アイテムを解析してから、まとめて編集する
  local jobs, problems = {}, {}
  for _, item in ipairs(items) do
    local take = reaper.GetActiveTake(item)
    local length = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
    local name = take and reaper.GetTakeName(take) or "(空のアイテム)"
    if not take or reaper.TakeIsMIDI(take) then
      problems[#problems + 1] = name .. ": 音声ではないため飛ばしました"
    elseif length > MAX_ITEM_LENGTH then
      problems[#problems + 1] = name .. ": 長すぎるため飛ばしました（曲を選択していませんか？）"
    else
      local samples = read_audio(take, length)
      local notes = samples and detect_notes(samples) or {}
      if #notes == 0 then
        problems[#problems + 1] = name .. ": 声を検出できませんでした"
      else
        local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        if not plan(notes, pos, next_item_start(item)) then
          problems[#problems + 1] = name .. ": 次のアイテムまでに収まらず、重なっています"
        end
        jobs[#jobs + 1] = { item = item, notes = notes }
      end
    end
  end

  if #jobs > 0 then
    local pitch_mode = USE_SOLOIST and find_soloist_mode() or nil
    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)
    for _, job in ipairs(jobs) do apply(job.item, job.notes, pitch_mode) end
    reaper.PreventUIRefresh(-1)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Auto split dialogue to beat", -1)
  end

  if #problems > 0 then
    reaper.MB(table.concat(problems, "\n"), "Auto split dialogue", 0)
  end
end

main()
