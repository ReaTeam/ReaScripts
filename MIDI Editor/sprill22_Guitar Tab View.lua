-- @description Guitar Tab View
-- @author sprill22
-- @version 2.25beta1
-- @changelog First ReaPack public beta. Includes editable guitar tab, notation, chord diagrams, a left-handed fretboard view, and an option to follow REAPER’s arrange grid.
-- @provides [main=main] .
-- @about
--   Guitar Tab View shows editable guitar tablature, standard notation, chord diagrams, and an interactive fretboard for the selected MIDI item in REAPER.
--
--   Select a MIDI item and run Guitar Tab View from the Main Action List. Click the timeline to set the entry position, then click a string and fret to insert a note. Drag a fretboard note to move it, or right-click it to set the chord root or delete the note.
--
--   Public beta. Tested on REAPER 7.86 on Windows. If you try it on macOS or Linux, please [report your results](https://github.com/sprill22/reaper-guitar-tab-view/issues/new) and include your OS and REAPER versions.

--[[
MIT License

Copyright (c) 2026 SPRILL22

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]

local r, g = reaper, gfx
local title = "Guitar Tab View"
local tuningKey, stringsKey = "P_EXT:GUITAR_TAB_TUNING_V1", "P_EXT:GUITAR_TAB_STRINGS_V1"
local rootsKey = "P_EXT:GUITAR_TAB_ROOTS_V1"
local standard = {64, 59, 55, 50, 45, 40}
local fretMax, epsilon = 24, 0.000001
local steps = {{"1/4", 1}, {"1/8", 0.5}, {"1/16", 0.25}, {"1/32", 0.125}, {"1/8T", 1/3}, {"1/16T", 1/6}}
local lengths = {{"1/1", 4}, {"1/2", 2}, {"1/4", 1}, {"1/8", 0.5}, {"1/16", 0.25}, {"1/32", 0.125}, {"1/8T", 1/3}, {"1/16T", 1/6}}
local presets = {
  {"Standard", standard}, {"Drop D", {64,59,55,50,45,38}},
  {"Half step down", {63,58,54,49,44,39}}, {"D standard", {62,57,53,48,43,38}}
}
local s = {grid=3, length=4, channel=0, velocity=96, origin=0, zoom=104,
           string=1, follow=true, buffer="", mouse=0}
local function clamp(v, lo, hi) return math.max(lo, math.min(v, hi)) end
local function tick(v) return math.floor(v + 0.5) end
local namesBySpelling = {
  Mixed = {"C","C#","D","Eb","E","F","F#","G","Ab","A","Bb","B"},
  Sharps = {"C","C#","D","D#","E","F","F#","G","G#","A","A#","B"},
  Flats = {"C","Db","D","Eb","E","F","Gb","G","Ab","A","Bb","B"}
}
local letters = "CDEFGAB"
local naturalPitch = {0,2,4,5,7,9,11}
local sharpOrder, flatOrder = "FCGDAEB", "BEADGCF"
local signatureNames = {}
for sharps = -7, 7 do
  local names = {}
  local order = sharps < 0 and flatOrder or sharpOrder
  local fallback = namesBySpelling[sharps < 0 and "Flats" or (sharps > 0 and "Sharps" or "Mixed")]
  for pc, name in ipairs(fallback) do names[pc] = name end
  for i = 1, #letters do
    local letter = letters:sub(i,i)
    local altered = order:find(letter,1,true) <= math.abs(sharps)
    local delta = altered and (sharps < 0 and -1 or 1) or 0
    local suffix = delta == -1 and "b" or (delta == 1 and "#" or "")
    names[(naturalPitch[i]+delta)%12+1] = letter..suffix
  end
  signatureNames[sharps] = names
end

local function pitchClassName(pc, ppq)
  local names = namesBySpelling[s.spelling]
  if not names then
    local signature = s.scaleSignature
    local changes = s.keySignatures or {}
    local low, high = 1, #changes
    while ppq and low <= high do
      local mid = (low+high)//2
      if changes[mid].ppq <= ppq+epsilon then
        signature, low = changes[mid].signature, mid+1
      else
        high = mid-1
      end
    end
    names = signatureNames[signature] or namesBySpelling.Mixed
  end
  return names[pc+1]
end

local function spelledPitch(p, ppq)
  local name = pitchClassName(p%12,ppq)
  local letter = letters:find(name:sub(1,1),1,true)
  local accidental = name:sub(2,2)
  local offset = accidental == "#" and 1 or (accidental == "b" and -1 or 0)
  local octave = (p-naturalPitch[letter]-offset)//12
  return name..(octave-1), octave*7+letter-1, accidental ~= "" and accidental or nil
end

local function noteName(p, ppq)
  return (spelledPitch(p,ppq))
end

local function loadKeySignatures(take)
  local ok, bytes = r.MIDI_GetAllEvts(take,"")
  local changes, offset, ppq = {}, 1, 0
  if ok then
    while offset <= #bytes do
      local delta, flags, msg
      delta, flags, msg, offset = string.unpack("<i4Bs4",bytes,offset)
      ppq = ppq+delta
      if msg:sub(1,2) == "\255\89" and flags & 2 == 0 then
        local index = #msg == 4 and 3 or (#msg == 5 and msg:byte(3)==2 and 4)
        local value = index and msg:byte(index)
        if value then
          local signature = value >= 128 and value-256 or value
          if signature >= -7 and signature <= 7 then
            changes[#changes+1] = {ppq=ppq,signature=signature}
          end
        end
      end
    end
    table.sort(changes,function(a,b) return a.ppq<b.ppq end)
  end
  local hasScale, root, scale = r.MIDI_GetScale(take)
  local signature
  if hasScale then
    local major = {[0]=0,[1]=-5,[2]=2,[3]=-3,[4]=4,[5]=-1,[6]=6,
                   [7]=1,[8]=-4,[9]=3,[10]=-2,[11]=5}
    if scale == 0xAB5 then signature = major[root]
    elseif scale == 0x5AD then signature = major[(root+3)%12] end
  end
  return changes,signature
end

local function message(value)
  s.status, s.statusUntil = value, r.time_precise() + 4.5
end
local function key(ppq, pitch, channel)
  return string.format("%.0f:%d:%d", ppq, pitch, channel)
end
local function tuningFrom(str)
  if not str or select(2,str:gsub(",", "")) ~= 5 then return nil end
  local values = {}
  for value in str:gmatch("[^,]+") do
    local p = math.tointeger(tonumber(value) or -1)
    if not p or p < 0 or p > 127 - fretMax then return nil end
    values[#values+1] = p
  end
  if #values == 6 then return values end
end
local function stringMap(str)
  local map = {}
  for id, lane in (str or ""):gmatch("([%-0-9]+:%d+:%d+)=(%d)") do
    lane = tonumber(lane)
    if lane >= 1 and lane <= 6 then map[id] = lane end
  end
  return map
end
local function rootMap(str)
  local map = {}
  for ppq, root in (str or ""):gmatch("(%-?%d+)=(%d+)") do
    root = tonumber(root)
    if root < 12 then map[tonumber(ppq)] = root end
  end
  return map
end
local function encodeMap(map)
  local entries = {}
  for id, lane in pairs(map) do entries[#entries+1] = id .. "=" .. lane end
  table.sort(entries)
  return "v1;" .. table.concat(entries, ";")
end
local function playable(p, lane, tuning)
  local fret = p - tuning[lane]
  return fret >= 0 and fret <= fretMax
end

local function gripScore(owners, tuning)
  local minFret, maxFret, total = fretMax, 0, 0
  local first, last, count = 6, 1, 0
  local crossings = 0
  for lane = 1, 6 do
    local note = owners[lane]
    if note then
      local fret = note.pitch - tuning[lane]
      if fret > 0 then
        minFret, maxFret = math.min(minFret,fret), math.max(maxFret,fret)
      end
      total = total + fret
      first, last, count = math.min(first,lane), lane, count+1
      for higher = first, lane-1 do
        local upper = owners[higher]
        if upper and upper.pitch < note.pitch then crossings = crossings + 1 end
      end
    end
  end
  local span = math.max(0,maxFret-minFret)
  local gaps = last-first+1-count
  return crossings, 4*span + maxFret + 2*gaps + total/4
end

-- Enumerate at most six strings, even when the source onset has extra notes.
local function eachGrip(notes, available, pinned, visit)
  local trial, movable, candidates = {}, {}, {}
  for _, note in ipairs(notes) do
    local fixed = pinned[note]
    if fixed then trial[fixed] = note end
  end
  for _, note in ipairs(notes) do
    if not pinned[note] then
      movable[#movable+1] = note
      local lanes = {}
      for lane = 1, 6 do
        if not trial[lane] and available(note,lane) then lanes[#lanes+1] = lane end
      end
      candidates[#movable] = lanes
    end
  end
  local function search(i)
    local note = movable[i]
    if not note then visit(trial) return end
    for _, lane in ipairs(candidates[i]) do
      if not trial[lane] then
        trial[lane] = note
        search(i+1)
        trial[lane] = nil
      end
    end
  end
  search(1)
end

local function gripLanes(owners)
  local lanes = {}
  for lane = 1, 6 do
    if owners[lane] then lanes[#lanes+1] = lane end
  end
  return lanes
end

local function positionOf(owners, tuning)
  local lowest = fretMax+1
  for lane, note in pairs(owners) do
    local fret = note.pitch-tuning[lane]
    if fret > 0 then lowest = math.min(lowest,fret) end
  end
  return lowest <= fretMax and lowest or 1
end

local function scoreGrip(shape,tuning,previous)
  local crossings,cost = gripScore(shape,tuning)
  local lanes = gripLanes(shape)
  if previous and #previous.lanes == #lanes then
    for i,lane in ipairs(lanes) do cost = cost+5*math.abs(lane-previous.lanes[i]) end
    cost = cost+math.abs(positionOf(shape,tuning)-previous.position)
  end
  return crossings,cost
end

local function chooseGrip(owners, tuning, available, previous)
  local notes, pinned = {}, {}
  local current = gripLanes(owners)
  for _, lane in ipairs(current) do
    local note = owners[lane]
    notes[#notes+1] = note
    if note.explicit == lane then pinned[note] = lane end
  end
  if #notes < 2 then return end
  local best
  local bestCrossings, bestCost = scoreGrip(owners,tuning,previous)
  eachGrip(notes,available,pinned,function(trial)
    local crossings, cost = scoreGrip(trial,tuning,previous)
    if crossings < bestCrossings or (crossings == bestCrossings and cost < bestCost) then
      best, bestCrossings, bestCost = {}, crossings, cost
      for lane, note in pairs(trial) do best[lane] = note end
    end
  end)
  if not best then return end
  for lane = 1, 6 do
    owners[lane] = best[lane]
  end
end

-- Match each onset to the available strings. With a span limit, try fret
-- windows that also contain the held notes and committed fingerings.
local function finger(notes, tuning, assigned)
  table.sort(notes,function(a,b)
    if a.a ~= b.a then return a.a < b.a end
    if a.pitch ~= b.pitch then return a.pitch > b.pitch end
    return a.index < b.index
  end)
  local busy, nextExplicit = {}, {}
  local previous
  for i = #notes,1,-1 do
    local n = notes[i]
    local lane = assigned[n.id]
    n.lane = nil
    n.explicit = lane and playable(n.pitch,lane,tuning) and lane or nil
    n.nextExplicit = {}
    for row = 1,6 do n.nextExplicit[row] = nextExplicit[row] end
    if n.explicit then nextExplicit[n.explicit] = n.a end
  end
  local i = 1
  while i <= #notes do
    local onset, j = notes[i].a,i
    while notes[j+1] and notes[j+1].a == onset do j = j+1 end
    local fixed = {}
    local low, high = fretMax+1,0
    local function include(n,lane)
      local fret = n.pitch-tuning[lane]
      if not n.muted and fret > 0 then low,high = math.min(low,fret),math.max(high,fret) end
    end
    for lane,n in pairs(busy) do
      if n.b <= onset then busy[lane] = nil else include(n,lane) end
    end
    for k = i,j do
      local n = notes[k]
      if n.explicit and not busy[n.explicit] and not fixed[n.explicit] then
        fixed[n.explicit] = n
        include(n,n.explicit)
      end
    end
    local context = previous and previous.finish >= onset and previous
    local function resolve(minimum,maximum)
      local owners, placed = {}, {}
      for lane,n in pairs(fixed) do owners[lane],placed[n] = n,true end
      local function available(n,lane)
        local fret = n.pitch-tuning[lane]
        return playable(n.pitch,lane,tuning) and not busy[lane]
           and (n.nextExplicit[lane] or math.huge) >= n.b
           and ((fret == 0 and not s.noOpenStrings) or (fret > 0 and fret >= minimum and fret <= maximum))
      end
      local function match(n,seen)
        local candidates = {}
        for lane = 1,6 do
          if not seen[lane] and available(n,lane) then candidates[#candidates+1] = lane end
        end
        table.sort(candidates,function(a,b)
          if tuning[a] == tuning[b] then return a < b end
          return tuning[a] > tuning[b]
        end)
        for _,lane in ipairs(candidates) do
          if not seen[lane] and not fixed[lane] then
            seen[lane] = true
            if not owners[lane] or match(owners[lane],seen) then
              owners[lane] = n
              return true
            end
          end
        end
        return false
      end
      local count = 0
      for k = i,j do
        local n = notes[k]
        if placed[n] or match(n,{}) then count = count+1 end
      end
      chooseGrip(owners,tuning,available,context)
      return owners,count
    end
    local owners
    if s.maxFretSpan then
      local span = s.maxFretSpan
      local first = math.max(1,high-span)
      local last = math.min(low,math.max(1,fretMax-span))
      local bestCount, bestCrossings, bestCost = -1,math.huge,math.huge
      for minimum = first,last do
        local shape,count = resolve(minimum,minimum+span)
        local crossings,cost = scoreGrip(shape,tuning,context)
        if count > bestCount or (count == bestCount and
           (crossings < bestCrossings or (crossings == bestCrossings and cost < bestCost))) then
          owners,bestCount,bestCrossings,bestCost = shape,count,crossings,cost
        end
      end
      if not owners then owners = resolve(1,0) end
    else
      owners = resolve(1,fretMax)
    end
    local lanes = gripLanes(owners)
    if #lanes >= 2 then
      local finish = math.huge
      for _,lane in ipairs(lanes) do finish = math.min(finish,owners[lane].b) end
      previous = {lanes=lanes,position=positionOf(owners,tuning),finish=finish}
    else
      previous = nil
    end
    for lane,n in pairs(owners) do n.lane,busy[lane] = lane,n end
    i = j+1
  end
end

-- Chord names use the pitch classes actually present at an onset.
local chordTypes = {
  {"", {0,4,7}}, {"m", {0,3,7}}, {"dim", {0,3,6}}, {"aug", {0,4,8}},
  {"sus2", {0,2,7}}, {"sus4", {0,5,7}}, {"5", {0,7}},
  {"7", {0,4,7,10}}, {"maj7", {0,4,7,11}}, {"m7", {0,3,7,10}},
  {"m(maj7)", {0,3,7,11}}, {"m7b5", {0,3,6,10}}, {"dim7", {0,3,6,9}},
  {"6", {0,4,7,9}}, {"m6", {0,3,7,9}}, {"add9", {0,2,4,7}}, {"m(add9)", {0,2,3,7}},
  {"7sus4", {0,5,7,10}}, {"7b5", {0,4,6,10}}, {"7#5", {0,4,8,10}},
  {"9", {0,2,4,7,10}}, {"maj9", {0,2,4,7,11}}, {"m9", {0,2,3,7,10}},
  {"6/9", {0,2,4,7,9}}, {"11", {0,2,4,5,7,10}}, {"m11", {0,2,3,5,7,10}},
  {"7(no5)", {0,4,10}}, {"maj7(no5)", {0,4,11}}, {"m7(no5)", {0,3,10}},
  {"9(no5)", {0,2,4,10}}, {"m9(no5)", {0,2,3,10}}
}
local chordNamesByRoot = {}
for root = 0, 11 do
  local names = {}
  for _, kind in ipairs(chordTypes) do
    local mask = 0
    for _, interval in ipairs(kind[2]) do mask = mask | (1 << ((root+interval)%12)) end
    if not names[mask] then names[mask] = kind[1] end
  end
  chordNamesByRoot[root] = names
end

local function chordName(notes, ppq)
  local mask, bass = 0, 127
  for _, note in ipairs(notes) do
    mask = mask | (1 << (note.pitch%12))
    bass = math.min(bass,note.pitch)
  end
  local bassClass = bass%12
  local forced = s.chordRoots and s.chordRoots[ppq]
  if forced and mask & (1 << forced) == 0 then forced = nil end
  local function nameAt(root, pitches)
    local suffix = chordNamesByRoot[root][pitches]
    if not suffix then return nil end
    local name = pitchClassName(root,ppq)..suffix
    if root ~= bassClass then name = name.."/"..pitchClassName(bassClass,ppq) end
    return name, suffix
  end
  local firstRoot = forced or bassClass
  for interval = 0, (forced and 0 or 11) do
    local root = (firstRoot+interval)%12
    local name, suffix = nameAt(root,mask)
    if name then return name, root, suffix, mask end
  end
  if forced and forced ~= bassClass then
    local upper = 0
    for _, note in ipairs(notes) do
      if note.pitch > bass then upper = upper | (1 << (note.pitch%12)) end
    end
    local name, suffix = nameAt(forced,upper)
    if name then return name, forced, suffix, upper end
  end
  local labels = {}
  for interval = 0, 11 do
    local pitchClass = (firstRoot+interval)%12
    if mask & (1 << pitchClass) ~= 0 then labels[#labels+1] = pitchClassName(pitchClass,ppq) end
  end
  if #labels == 1 then return labels[1] .. " oct/unison", bassClass, nil, mask end
  if forced then labels[1] = labels[1].." (root)" end
  return table.concat(labels," "), forced, nil, mask
end

local tensionNames = {[1]="b9",[2]="9",[3]="#9",[5]="11",[6]="#11",[8]="b13",[9]="13"}
local commonTensions = {
  ["Major"] = {{2},{6,"Lydian"}},
  ["Major seventh"] = {{2},{6,"Lydian"},{9}},
  ["Minor"] = {{2},{5}},
  ["Minor seventh"] = {{2},{5},{8,"Aeolian"},{9,"Dorian"}},
  ["Minor-major seventh"] = {{2},{5},{9}},
  ["Half-diminished"] = {{2,"Locrian natural 2"},{5},{8}},
  ["Dominant seventh"] = {{1,"altered"},{2},{3,"altered"},{6,"Lydian dominant or altered"},{8,"altered"},{9}},
  ["Dominant sus4"] = {{2},{9}}
}

local function chordTensions(notes, ppq)
  local name, root, suffix, mask = chordName(notes,ppq)
  local function has(interval, candidate)
    return mask & (1 << (((candidate or root)+interval)%12)) ~= 0
  end
  local function dominant(candidate)
    return has(4,candidate) and has(10,candidate) and not has(11,candidate)
  end
  local inferred
  if not root then
    local best = -1
    for pc = 0,11 do
      if has(0,pc) and dominant(pc) then
        -- An intact fifth helps distinguish a root from its tritone substitute.
        local evidence = has(7,pc) and 1 or 0
        if evidence > best then inferred, best = pc, evidence
        elseif evidence == best then inferred = nil end
      end
    end
    root = inferred
  end
  if not root then return name.."\n\nSet a root on the fretboard to analyze this voicing." end

  local diminished = suffix == "dim" or suffix == "dim7"
  local halfDiminished = suffix == "m7b5" or (has(3) and has(6) and has(10) and not has(4) and not has(7))
  local sus2 = suffix == "sus2"
  local sus4 = suffix == "sus4" or suffix == "7sus4"
  local family
  if not diminished then
    if halfDiminished then family = "Half-diminished"
    elseif suffix == "7sus4" then family = "Dominant sus4"
    elseif dominant(root) then family = "Dominant seventh"
    elseif has(4) then family = has(11) and "Major seventh" or "Major"
    elseif has(3) then
      family = has(11) and "Minor-major seventh" or (has(10) and "Minor seventh" or "Minor")
    end
  end

  local sounding = {}
  for _, interval in ipairs({1,2,3,5,6,8,9}) do
    if has(interval) then
      local label = tensionNames[interval]
      if interval == 2 and sus2 or interval == 3 and not has(4) or interval == 5 and sus4 then
        label = nil
      elseif interval == 6 then
        if diminished or halfDiminished then label = nil
        elseif suffix == "7b5" then label = "b5 (altered fifth)"
        elseif not has(7) then label = "#11 or b5" end
      elseif interval == 8 then
        if suffix == "aug" or suffix == "7#5" then label = "#5 (altered fifth)"
        elseif has(4) and not has(7) then label = "b13 or #5" end
      elseif interval == 9 then
        if suffix == "dim7" then label = nil
        elseif not has(10) and not has(11) then label = "6 (added sixth)" end
      end
      if label then sounding[#sounding+1] = label end
    end
  end

  local options = {}
  for _, item in ipairs(commonTensions[family] or {}) do
    local interval, context = item[1],item[2]
    if not has(interval) then
      options[#options+1] = tensionNames[interval]..(context and " ("..context..")" or "")
    end
  end
  local rootName = pitchClassName(root,ppq)
  local heading = inferred and rootName.." dominant seventh family (inferred root)" or name.."  |  Root "..rootName
  local content = heading.."\n\nSounding tensions and alterations\n"
    ..(#sounding > 0 and table.concat(sounding,", ") or "None detected")
  content = content.."\n\nCommon additional tensions or alternatives\n"
    ..(#options > 0 and table.concat(options,", ") or (family and "None listed beyond those already sounding" or "No suggestions for this chord family"))
  return content.."\n\nOptions depend on the key, chord progression, and voicing."
end

local function collectChords(notes, tuning)
  local chords, active, i = {}, {}, 1
  while i <= #notes do
    local first = notes[i]
    local j, picked = i, nil
    local group = {}
    for _, note in ipairs(active) do
      if note.b > first.a+epsilon then group[#group+1] = note end
    end
    while notes[j] and notes[j].a == first.a do
      local note = notes[j]
      if not note.muted and note.b > note.a+epsilon then
        group[#group+1] = note
        if not picked or note.lane then picked = note end
      end
      j = j+1
    end
    active = group

    if picked and #group > 1 then
      local frets, owners = {}, {}
      local highest, unplaced = 0, 0
      for _, note in ipairs(group) do
        if note.lane then
          local fret = note.pitch-tuning[note.lane]
          frets[note.lane], owners[note.lane] = fret, note
          highest = math.max(highest,fret)
        else
          unplaced = unplaced+1
        end
      end
      local base = positionOf(owners,tuning)
      local name, root = chordName(group,first.a)
      local roots = {}
      for lane, note in pairs(owners) do roots[lane] = note.pitch%12 == root end
      chords[#chords+1] = {note=picked, a=first.a, start=first.start, name=name, roots=roots,
                           frets=frets, base=base, rows=math.max(4,highest-base+1), unplaced=unplaced}
    end
    i = j
  end
  return chords
end

local function setOrigin(value)
  local l = s.layout
  s.origin = clamp(value, s.first, math.max(s.first, s.last - (l and l.width or 700)/s.zoom))
end
local function refresh(force)
  local project = r.EnumProjects(-1, "")
  local item = r.GetSelectedMediaItem(project, 0)
  local take = item and r.GetActiveTake(item)
  if take and not r.TakeIsMIDI(take) then take = nil end
  local version = r.GetProjectStateChangeCount(project)
  local changedTake = s.project ~= project or s.take ~= take
  if not force and not changedTake and s.version == version then return end
  s.project, s.take, s.version = project, take, version
  s.notes, s.chords, s.byId, s.assignments, s.tuning, s.readOnly, s.period = {}, {}, {}, {}, standard, nil, nil
  if changedTake then
    s.noteId, s.buffer, s.status, s.drag = nil, "", nil, nil
    s.scoreScroll, s.scoreDrag, s.scoreReveal, s.neckDrag = 0, nil, nil, nil
  end
  if not take then return end

  local start = r.GetMediaItemInfo_Value(item, "D_POSITION")
  local finish = start + r.GetMediaItemInfo_Value(item, "D_LENGTH")
  s.first, s.last = r.TimeMap2_timeToQN(project, start), r.TimeMap2_timeToQN(project, finish)
  s.takeName = r.GetTakeName(take)
  local _, tuning = r.GetSetMediaItemTakeInfo_String(take, tuningKey, "", false)
  local _, assigned = r.GetSetMediaItemTakeInfo_String(take, stringsKey, "", false)
  local _, roots = r.GetSetMediaItemTakeInfo_String(take, rootsKey, "", false)
  s.tuning, s.assignments, s.chordRoots = tuningFrom(tuning) or standard, stringMap(assigned), rootMap(roots)

  local ppqFirst = r.MIDI_GetPPQPosFromProjQN(take, s.first)
  local ppqLast = r.MIDI_GetPPQPosFromProjQN(take, s.last)
  if r.GetMediaItemInfo_Value(item, "B_LOOPSRC") ~= 0 then
    local sourceLength, inQN = r.GetMediaSourceLength(r.GetMediaItemTake_Source(take))
    local rate = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
    if inQN and rate > 0 then
      local period = tick(r.MIDI_GetPPQPosFromProjQN(take, s.first + sourceLength/rate) - ppqFirst)
      if period > 0 and (ppqLast > period + 0.5 or ppqFirst < -0.5) then
        s.period, s.readOnly = period, "Looped source. Glue the item to edit its repetitions."
      end
    end
  end
  if (math.floor(r.GetMediaItemInfo_Value(item, "C_LOCK")) & 1) ~= 0 then
    s.readOnly = "Locked item. Unlock it in REAPER to edit."
  end
  local _, count = r.MIDI_CountEvts(take)
  for index = 0, count-1 do
    local ok, _, muted, a, b, channel, pitch = r.MIDI_GetNote(take, index)
    if ok then
      local n = {index=index, a=a, b=b, channel=channel, pitch=pitch, muted=muted,
                 id=key(a,pitch,channel), start=r.MIDI_GetProjQNFromPPQPos(take,a),
                 finish=r.MIDI_GetProjQNFromPPQPos(take,b)}
      s.notes[#s.notes+1] = n
      if s.byId[n.id] == nil then s.byId[n.id] = n else s.byId[n.id] = false end
    end
  end
  s.keySignatures, s.scaleSignature = loadKeySignatures(take)
  finger(s.notes, s.tuning, s.assignments)
  s.chords = collectChords(s.notes,s.tuning)
  s.hasUnplaced = false
  for _, note in ipairs(s.notes) do if not note.lane then s.hasUnplaced = true break end end
  s.chordAt = {}
  for _, chord in ipairs(s.chords) do s.chordAt[chord.a] = chord end
  s.sections = {}
  local total = r.CountProjectMarkers(project)
  for index = 0,total-1 do
    local ok, _, time, _, name = r.EnumProjectMarkers3(project,index)
    if ok ~= 0 and name and name ~= "" then
      s.sections[#s.sections+1] = {qn=r.TimeMap2_timeToQN(project,time),name=name}
    end
  end
  if changedTake then
    local cursor = r.TimeMap2_timeToQN(project, r.GetCursorPositionEx(project))
    s.cursor = cursor >= s.first and cursor < s.last and cursor or s.first
    local width = s.layout and s.layout.width or 850
    s.zoom = clamp(width/math.min(math.max(s.last-s.first, 4), 16), 20, 180)
    setOrigin(s.cursor > s.first + width/s.zoom and s.cursor - width/s.zoom*0.25 or s.first)
  else
    s.cursor = clamp(s.cursor, s.first, math.max(s.first, s.last-epsilon))
    setOrigin(s.origin)
    if s.noteId then
      local note = s.byId[s.noteId]
      if not note then s.noteId = nil
      elseif note.lane then s.string = note.lane end
    end
  end
end

local function edit(description, perform)
  r.Undo_BeginBlock2(s.project)
  local ran, result = xpcall(perform, debug.traceback)
  r.Undo_EndBlock2(s.project, title .. " - " .. description, ran and result and 4 or 0)
  if not ran then
    message("Edit failed. See the ReaScript console.")
    r.ShowConsoleMsg(result .. "\n")
  elseif not result then
    message("REAPER rejected the edit.")
  end
  r.UpdateArrange()
  refresh(true)
  return ran and result
end
local function ready()
  if not s.take then return false end
  if s.readOnly then message(s.readOnly) return false end
  return true
end
local function selected() return s.noteId and s.byId[s.noteId] or nil end
local function updateArrangeGrid()
  if not s.followArrangeGrid then s.arrangeGrid = nil return end
  local _, division, mode, amount = r.GetSetProjectGrid(s.project,false)
  if not division or division <= 0 then s.arrangeGrid = nil return end
  local grid = s.arrangeGrid or {}
  grid.bars = mode == 3 and 1 or (division > 1 and tick(division) or nil)
  grid.step = division*4
  grid.swing = mode == 1 and clamp(amount or 0,-1,1)/2 or 0
  s.arrangeGrid = grid
end

local function gridPoint(first, step, swing, index)
  return first+(index+(index % 2 == 1 and swing or 0))*step
end

local function arrangeGridBounds(qn)
  local grid = s.arrangeGrid
  local measure, first, last = r.TimeMap_QNToMeasures(s.project,qn)
  if grid.bars then
    if grid.bars > 1 then
      local startMeasure = ((measure-1)//grid.bars)*grid.bars
      first = select(2,r.TimeMap_GetMeasureInfo(s.project,startMeasure))
      last = select(2,r.TimeMap_GetMeasureInfo(s.project,startMeasure+grid.bars))
    end
    return first,last
  end
  local around = math.floor((qn-first)/grid.step)
  local before, after = first,last
  for i = math.max(1,around-1),around+2 do
    local at = gridPoint(first,grid.step,grid.swing,i)
    if at >= last-epsilon then break end
    if at <= qn then before = at
    else after = at break end
  end
  return before,after
end

local function advanceGrid(qn, direction)
  if direction == 0 or not s.arrangeGrid then return qn+direction*steps[s.grid][2] end
  local before, after = arrangeGridBounds(qn+direction*epsilon*4)
  return direction < 0 and before or after
end

local function snap(qn)
  qn = clamp(qn, s.first, math.max(s.first,s.last-epsilon))
  if s.arrangeGrid then
    local before, after = arrangeGridBounds(qn)
    if after < s.last-epsilon and after-qn <= qn-before then return math.max(s.first,after) end
    return math.max(s.first,before)
  end
  local _, first, last = r.TimeMap_QNToMeasures(s.project, qn)
  local step = steps[s.grid][2]
  local position = first + tick((qn-first)/step)*step
  if position >= last-epsilon then position = last end
  if position >= s.last-epsilon then
    position = first + math.max(0,math.ceil((math.min(last,s.last)-first-epsilon)/step)-1)*step
  end
  return math.max(s.first,position)
end
local function seek(qn)
  r.SetEditCurPos2(s.project, r.TimeMap2_QNToTime(s.project, qn), true, true)
end
local function reveal(qn)
  if s.notation and s.layout.viewport then s.scoreReveal = qn return end
  local width = s.layout.width/s.zoom
  if qn < s.origin or qn > s.origin + width - 0.1 then setOrigin(qn - width*0.2) end
end
local function selectCell(qn, lane)
  s.cursor, s.string, s.noteId, s.buffer = snap(qn), lane, nil, ""
  reveal(s.cursor)
end

local function changeNote(n, lane, pitch, start, duration, description)
  if not ready() then return false end
  if not playable(pitch, lane, s.tuning) then
    message("That pitch is outside frets 0-24 on this string.") return false
  end
  local a, b
  if start then
    if start < s.first-epsilon or start >= s.last-epsilon then
      message("The note must start inside the MIDI item.") return false
    end
    a = tick(r.MIDI_GetPPQPosFromProjQN(s.take, start))
    b = tick(r.MIDI_GetPPQPosFromProjQN(s.take, math.min(start+duration, s.last)))
  else
    -- Fretboard drags preserve the original MIDI event boundaries.
    a, b = n.a, n.b
  end
  if b <= a then message("There is no room for a note here.") return false end
  local channel = n and n.channel or s.channel
  for _, other in ipairs(s.notes) do
    if other ~= n and a < other.b and b > other.a then
      if other.pitch == pitch and other.channel == channel then
        message("Overlapping notes with the same pitch and MIDI channel are ambiguous.") return false
      end
      if other.lane == lane then
        message("This string already has a note at that position.") return false
      end
    end
  end

  local id = key(a, pitch, channel)
  local map = {}
  for oldId, oldLane in pairs(s.assignments) do
    if s.byId[oldId] then map[oldId] = oldLane end
  end
  if n then map[n.id] = nil end
  map[id] = lane
  local success = edit(description, function()
    local saved, events = r.MIDI_GetAllEvts(s.take, "")
    if not saved then return false end
    local ok
    if n then
      ok = r.MIDI_SetNote(s.take, n.index, nil, nil, a, b, nil, pitch, nil, true)
    else
      ok = r.MIDI_InsertNote(s.take, false, false, a, b, channel, pitch, s.velocity, true)
    end
    if ok then
      ok = r.GetSetMediaItemTakeInfo_String(s.take, stringsKey, encodeMap(map), true)
    end
    if not ok then r.MIDI_SetAllEvts(s.take, events) end
    r.MIDI_Sort(s.take)
    return ok
  end)
  if success then
    s.noteId, s.string, s.buffer, s.repeatNumber = id, lane, "", 0
    if start then
      local note = s.byId[id]
      s.cursor = note and note.start or start
      reveal(s.cursor)
    end
  end
  return success
end
local function enterFret()
  if s.buffer == "" then return end
  local fret = tonumber(s.buffer)
  if fret > fretMax then
    message("Enter a fret from 0 to 24.") s.buffer = "" return
  end
  local n = selected()
  local duration = n and n.finish - n.start or lengths[s.length][2]
  changeNote(n, s.string, s.tuning[s.string]+fret, n and n.start or s.cursor,
             duration, n and "Change fret" or "Insert note")
end
local function removeNote()
  local n = selected()
  if not n or not ready() then return end
  local map = {}
  for id, lane in pairs(s.assignments) do
    if id ~= n.id and s.byId[id] then map[id] = lane end
  end
  if edit("Delete note", function()
    local saved, events = r.MIDI_GetAllEvts(s.take, "")
    if not saved then return false end
    if not r.MIDI_DeleteNote(s.take, n.index) then return false end
    local ok = r.GetSetMediaItemTakeInfo_String(s.take, stringsKey, encodeMap(map), true)
    if not ok then r.MIDI_SetAllEvts(s.take, events) end
    r.MIDI_Sort(s.take)
    return ok
  end) then s.noteId, s.buffer = nil, "" end
end
local function createItem()
  local track = r.GetSelectedTrack(s.project, 0)
  if not track then message("Select a track in REAPER first.") return end
  local a, b = r.GetSet_LoopTimeRange2(s.project, false, false, 0, 0, false)
  if b <= a then
    a = r.GetCursorPositionEx(s.project)
    local _, _, endQN = r.TimeMap_QNToMeasures(s.project, r.TimeMap2_timeToQN(s.project,a))
    b = r.TimeMap2_QNToTime(s.project, endQN)
  end
  if b <= a then message("Select a time range for the new item.") return end
  edit("Create MIDI item", function()
    local item = r.CreateNewMIDIItemInProj(track, a, b, false)
    if not item then return false end
    local take = r.GetActiveTake(item)
    r.GetSetMediaItemTakeInfo_String(take, "P_NAME", "Guitar Tab", true)
    r.SetMediaItemInfo_Value(item, "B_LOOPSRC", 0)
    r.SelectAllMediaItems(s.project, false)
    r.SetMediaItemSelected(item, true)
    return true
  end)
end
local function setTuning(tuning)
  if not tuning or not ready() then return end
  edit("Change tuning", function()
    return r.GetSetMediaItemTakeInfo_String(s.take, tuningKey, table.concat(tuning, ","), true)
  end)
  local n = selected()
  if n and n.lane then s.string = n.lane else s.noteId = nil end
  s.buffer = ""
end

local palettes = {
  Dark = {
    background={0.063,0.081,0.111}, panel={0.093,0.117,0.151}, raised={0.124,0.157,0.199},
    border={0.26,0.30,0.36}, muted={0.67,0.73,0.80}, text={0.93,0.96,0.98},
    teal={0.35,0.90,0.77}, tealShade={0.13,0.30,0.30}, pale={0.77,0.91,0.89},
    amber={1,0.73,0.43}, ink={0.06,0.12,0.15},
    fretboard={0.074,0.10,0.14}, fretWire={0.61,0.69,0.77}, inlay={0.34,0.42,0.51},
    root={1,0.77,0.34},
    tabLine={0.26,0.30,0.36}, beatLine={0.26,0.30,0.36},
    stringRail={0.34,0.39,0.45}, stringBar={0.40,0.46,0.53},
    noteFill={0.13,0.30,0.30}, noteInk={0.96,0.98,0.99}, noteTail={0.13,0.30,0.30},
    mutedFill={0.26,0.30,0.36}, mutedTail={0.26,0.30,0.36}
  },
  Light = {
    background={0.97,0.98,0.99}, panel={0.91,0.93,0.96}, raised={0.99,0.99,1},
    border={0.65,0.70,0.77}, muted={0.28,0.34,0.42}, text={0.08,0.13,0.20},
    teal={0.00,0.38,0.33}, tealShade={0.80,0.93,0.90}, pale={0.10,0.27,0.28},
    amber={0.55,0.27,0.02}, ink={1,1,1},
    fretboard={0.89,0.92,0.95}, fretWire={0.32,0.40,0.50}, inlay={0.62,0.68,0.75},
    root={0.60,0.28,0.01},
    tabLine={0.39,0.46,0.54}, beatLine={0.57,0.63,0.70},
    stringRail={0.60,0.65,0.71}, stringBar={0.53,0.58,0.65},
    noteFill={0.04,0.32,0.28}, noteInk={1,1,1}, noteTail={0.24,0.44,0.40},
    mutedFill={0.32,0.37,0.43}, mutedTail={0.43,0.48,0.54}
  },
  Monochrome = {
    background={0.055,0.055,0.055}, panel={0.10,0.10,0.10}, raised={0.13,0.13,0.13},
    border={0.32,0.32,0.32}, muted={0.72,0.72,0.72}, text={0.97,0.97,0.97},
    teal={0.84,0.84,0.84}, tealShade={0.25,0.25,0.25}, pale={0.93,0.93,0.93},
    amber={0.94,0.94,0.94}, ink={0.04,0.04,0.04},
    fretboard={0.08,0.08,0.08}, fretWire={0.61,0.61,0.61}, inlay={0.40,0.40,0.40},
    root={0.99,0.99,0.99},
    tabLine={0.42,0.42,0.42}, beatLine={0.31,0.31,0.31},
    stringRail={0.40,0.40,0.40}, stringBar={0.48,0.48,0.48},
    noteFill={0.26,0.26,0.26}, noteInk={0.98,0.98,0.98}, noteTail={0.46,0.46,0.46},
    mutedFill={0.35,0.35,0.35}, mutedTail={0.36,0.36,0.36}
  }
}
local themeSection = "GuitarTabEditor"
s.noOpenStrings = r.GetExtState(themeSection,"NoOpenStrings") == "1"
s.leftHanded = r.GetExtState(themeSection,"LeftHanded") == "1"
local savedSpan = math.tointeger(tonumber(r.GetExtState(themeSection,"MaximumFretSpan")) or -1)
s.maxFretSpan = savedSpan and savedSpan >= 0 and savedSpan < fretMax and savedSpan or nil
local themeMode = r.GetExtState(themeSection,"Theme")
if not palettes[themeMode] then themeMode = "Auto" end
local basePalette, palette = palettes.Dark, palettes.Dark
local accentHue = tonumber(r.GetExtState(themeSection,"AccentHue"))
if not accentHue or not (accentHue >= 0 and accentHue < 360) then accentHue = nil end
local appliedBase, appliedHue
s.followArrangeGrid = r.GetExtState(themeSection,"FollowArrangeGrid") == "1"
s.notation = r.GetExtState(themeSection,"Notation") ~= "0"
s.scoreScale = clamp(tonumber(r.GetExtState(themeSection,"ScoreScale")) or 100,75,150)
s.spelling = r.GetExtState(themeSection,"Spelling")
if not namesBySpelling[s.spelling] or s.spelling == "Mixed" then s.spelling = "Auto" end

local function hueColor(hue, saturation, lightness)
  local function channel(offset)
    local phase = (offset+hue/30)%12
    return lightness-saturation*math.min(lightness,1-lightness)*math.max(-1,math.min(phase-3,9-phase,1))
  end
  return {channel(0),channel(8),channel(4)}
end

local accentRoles = {
  Dark = {teal={0.72,0.73}, tealShade={0.32,0.25}, pale={0.48,0.85},
          noteFill={0.36,0.24}, noteTail={0.40,0.32}},
  Light = {teal={0.70,0.23}, tealShade={0.48,0.89}, pale={0.50,0.20},
           noteFill={0.64,0.22}, noteTail={0.35,0.40}}
}

local function updatePalette()
  basePalette = palettes[themeMode]
  if not basePalette then
    basePalette = palettes.Dark
    local native = r.GetThemeColor("col_main_bg",0)
    if native ~= -1 then
      local red, green, blue = r.ColorFromNative(native)
      if 0.2126*red + 0.7152*green + 0.0722*blue >= 145 then basePalette = palettes.Light end
    end
  end
  if basePalette == appliedBase and accentHue == appliedHue then return end
  appliedBase, appliedHue = basePalette, accentHue
  palette = basePalette
  if not accentHue or basePalette == palettes.Monochrome then return end
  local roles = basePalette == palettes.Light and accentRoles.Light or accentRoles.Dark
  palette = setmetatable({}, {__index=basePalette})
  for name, values in pairs(roles) do palette[name] = hueColor(accentHue,values[1],values[2]) end
end
local function color(name, alpha)
  local c = palette[name]
  g.set(c[1], c[2], c[3], alpha or 1)
end
local renderScale, renderOffsetY = 1, 0
local loadedScoreScale
local fonts = {
  {"Arial",15}, {"Arial",25,string.byte("b")}, {"Arial",14},
  {"Arial",16,string.byte("b")}, {"Segoe UI Symbol",39}
}
local function loadFonts(scale, offset)
  for slot, font in ipairs(fonts) do
    g.setfont(slot+offset,font[1],tick(font[2]*scale),font[3] or 0)
  end
end
local function setFont(slot)
  g.setfont(renderScale == 1 and slot or slot+#fonts)
end
local function measureText(value)
  local w,h = g.measurestr(value)
  return w/renderScale,h/renderScale
end
local function pixelY(y)
  return y*renderScale+renderOffsetY
end
local function paintLine(x1,y1,x2,y2,aa)
  g.line(x1*renderScale,pixelY(y1),x2*renderScale,pixelY(y2),aa)
end
local function paintCircle(x,y,radius,filled,aa)
  g.circle(x*renderScale,pixelY(y),radius*renderScale,filled,aa)
end
local function rect(x,y,w,h,c,filled)
  if w <= 0 or h <= 0 then return end
  color(c)
  g.rect(x*renderScale,pixelY(y),w*renderScale,h*renderScale,filled == false and 0 or 1)
end
local function line(x1,y1,x2,y2,c)
  color(c)
  paintLine(x1,y1,x2,y2,0)
end
local function label(str,x,y,c,font,right)
  setFont(font or 1)
  color(c or "text")
  g.x, g.y = x*renderScale,pixelY(y)
  if right then g.drawstr(str,0,right*renderScale,pixelY(y+40)) else g.drawstr(str) end
end
local function mousePosition()
  if s.scorePointer then return s.scorePointer.x,s.scorePointer.y end
  return g.mouse_x,g.mouse_y
end

local function hover(x,y,w,h)
  local mx,my = mousePosition()
  return mx >= x and mx < x+w and my >= y and my < y+h
end
local buttonHeight = 24
local function button(str,x,y,w,active,run,tip)
  local h = buttonHeight
  local over = hover(x,y,w,h)
  rect(x,y,w,h,active and "tealShade" or (over and "border" or "raised"))
  rect(x,y,w,h,active and "teal" or "border",false)
  setFont(1)
  local tw, th = measureText(str)
  label(str,x+(w-tw)/2,y+(h-th)/2,active and "teal" or "text")
  if run then s.buttons[#s.buttons+1] = {x=x,y=y,w=w,h=h,run=run,tip=tip} end
end
local function drawTooltip(now)
  local target
  if g.mouse_cap & 3 == 0 then
    for _, b in ipairs(s.buttons) do
      if b.tip and hover(b.x,b.y,b.w,b.h) then target = b break end
    end
  end
  if not target then s.tooltip = nil return end
  local previous = s.tooltip
  if not previous or previous.tip ~= target.tip or previous.x ~= target.x or previous.y ~= target.y then
    s.tooltip = {tip=target.tip,x=target.x,y=target.y,since=now}
    return
  end
  if now-previous.since < 0.5 then return end

  setFont(3)
  local tw, th = measureText(target.tip)
  local w, h = math.min(tw+20,g.w-12),th+12
  if w <= 16 or g.h < h+12 then return end
  local x = clamp(target.x,6,g.w-w-6)
  local y = target.y+target.h+5
  if y+h > g.h-6 then y = math.max(6,target.y-h-5) end
  rect(x,y,w,h,"raised")
  rect(x,y,w,h,"muted",false)
  label(target.tip,x+10,y+6,"text",3,x+w-8)
end

local function menu(names)
  g.x, g.y = g.mouse_x, g.mouse_y
  return g.showmenu(table.concat(names,"|"))
end
local function chooseScoreScale()
  local options, names = {75,85,100,115,125,150}, {}
  for i, scale in ipairs(options) do
    names[i] = (scale == s.scoreScale and "!" or "")..scale.."%"
  end
  local scale = options[menu(names)]
  if not scale or scale == s.scoreScale then return end
  s.scoreScroll = (s.scoreScroll or 0)*scale/s.scoreScale
  s.scoreScale = scale
  r.SetExtState(themeSection,"ScoreScale",tostring(scale),true)
end

local function chooseSpelling()
  local modes, names = {"Auto","Sharps","Flats"}, {"Auto","Prefer sharps","Prefer flats"}
  for i, mode in ipairs(modes) do
    if mode == s.spelling then names[i] = "!"..names[i] end
  end
  local mode = modes[menu(names)]
  if mode and mode ~= s.spelling then
    s.spelling = mode
    r.SetExtState(themeSection,"Spelling",mode,true)
    refresh(true)
  end
end

local huePresets = {{"Red",0},{"Orange",30},{"Gold",50},{"Green",125},
                    {"Teal",168},{"Blue",215},{"Violet",270},{"Pink",320}}

local function chooseHue()
  local names = {(accentHue == nil and "!" or "").."Default teal"}
  for _, preset in ipairs(huePresets) do
    names[#names+1] = (accentHue == preset[2] and "!" or "")..preset[1]
  end
  names[#names+1] = "Custom hue..."
  local choice = menu(names)
  if choice == 0 then return end
  local hue
  if choice == #names then
    local ok, value = r.GetUserInputs("Accent hue",1,"Hue in degrees (0-359)",tostring(accentHue or 168))
    if not ok then return end
    hue = math.tointeger(tonumber(value) or -1)
    if not hue or hue < 0 or hue > 359 then message("Enter a whole hue from 0 to 359.") return end
  elseif choice > 1 then
    hue = huePresets[choice-1][2]
  end
  accentHue = hue
  if hue then r.SetExtState(themeSection,"AccentHue",tostring(hue),true)
  else r.DeleteExtState(themeSection,"AccentHue",true) end
  updatePalette()
end

local function chooseTheme()
  local modes, names = {"Auto","Light","Dark","Monochrome"}, {}
  for i, mode in ipairs(modes) do
    names[i] = (mode == themeMode and "!" or "") .. (mode == "Auto" and "Follow REAPER theme" or mode)
  end
  if themeMode ~= "Monochrome" then names[#names+1] = "Accent hue..." end
  local choice = menu(names)
  if choice > #modes then chooseHue() return end
  local mode = modes[choice]
  if mode then
    themeMode = mode
    r.SetExtState(themeSection,"Theme",mode,true)
    updatePalette()
  end
end

local function chooseFingering()
  local span = s.maxFretSpan and tostring(s.maxFretSpan) or "Unlimited"
  local choice = menu({(s.noOpenStrings and "!" or "").."No open strings",
                       "Maximum fret span ("..span..")...",
                       (s.leftHanded and "!" or "").."Left-handed view"})
  if choice == 3 then
    s.leftHanded = not s.leftHanded
    r.SetExtState(themeSection,"LeftHanded",s.leftHanded and "1" or "0",true)
    return
  elseif choice == 1 then
    s.noOpenStrings = not s.noOpenStrings
    r.SetExtState(themeSection,"NoOpenStrings",s.noOpenStrings and "1" or "0",true)
  elseif choice == 2 then
    local options = {"Unlimited"}
    for frets = 0,23 do options[#options+1] = tostring(frets) end
    for i,label in ipairs(options) do
      if label == span then options[i] = "!"..label end
    end
    local limit = menu(options)
    if limit == 0 then return end
    s.maxFretSpan = limit > 1 and limit-2 or nil
    r.SetExtState(themeSection,"MaximumFretSpan",s.maxFretSpan and tostring(s.maxFretSpan) or "",true)
  else
    return
  end
  refresh(true)
end

local function showChordTensions(chord)
  local notes = {}
  for _, note in ipairs(s.notes) do
    if note.a > chord.a then break end
    if not note.muted and note.b > chord.a+epsilon then notes[#notes+1] = note end
  end
  r.ShowMessageBox(chordTensions(notes,chord.a),"Advanced chord tensions",0)
end

local function choosePosition(n)
  if not s.take then return end
  local chord = s.chordAt[n.a]
  local tensionsLabel = "Advanced chord tensions..."
  local notes, others, held, pinned = {}, {}, {}, {}
  local canAssign = not s.readOnly
  for _, note in ipairs(s.notes) do
    if note.a == n.a then
      if not s.byId[note.id] then canAssign = false end
      notes[#notes+1] = note
    elseif note.lane then
      others[#others+1] = note
      if not note.muted and note.a < n.a and note.b > n.a+epsilon then
        held[#held+1] = note
        pinned[note] = note.lane
      end
    end
  end
  if not canAssign or #notes > 6 then
    if chord then
      if menu({tensionsLabel}) == 1 then showChordTensions(chord) end
    elseif #notes > 6 then
      message("This onset has more notes than strings.")
    elseif not s.readOnly then
      message("Resolve duplicate notes in REAPER's MIDI editor.")
    else
      ready()
    end
    return
  end
  local function available(note,lane)
    if not playable(note.pitch,lane,s.tuning) or (s.noOpenStrings and note.pitch == s.tuning[lane]) then return false end
    for _, other in ipairs(others) do
      if other.lane == lane and other.a < note.b and other.b > note.a
         and (other.a < note.a or other.explicit == lane) then return false end
    end
    return true
  end
  local positions = {}
  local sounding = {}
  for _, note in ipairs(held) do sounding[#sounding+1] = note end
  for _, note in ipairs(notes) do sounding[#sounding+1] = note end
  if #sounding <= 6 then eachGrip(sounding,available,pinned,function(shape)
    local low, high = fretMax+1,0
    for lane,note in pairs(shape) do
      local fret = note.pitch-s.tuning[lane]
      if s.noOpenStrings and fret == 0 then return end
      if fret > 0 then low,high = math.min(low,fret),math.max(high,fret) end
    end
    if s.maxFretSpan and high-low > s.maxFretSpan then return end
    local position = positionOf(shape,s.tuning)
    local crossings, cost = gripScore(shape,s.tuning)
    local candidate = positions[position]
    if not candidate or crossings < candidate.crossings or (crossings == candidate.crossings and cost < candidate.cost) then
      local lanes, frets = {}, {}
      for lane = 6, 1, -1 do
        local note = shape[lane]
        frets[#frets+1] = note and tostring(note.pitch-s.tuning[lane]) or "x"
        if note then lanes[note.id] = lane end
      end
      positions[position] = {lanes=lanes, grip=table.concat(frets,"-"), crossings=crossings, cost=cost}
    end
  end) end
  local names, options = {"Automatic fingering"}, {}
  for position = 1, fretMax do
    local candidate = positions[position]
    if candidate then
      names[#names+1] = "Position " .. position .. "   " .. candidate.grip
      options[#names] = candidate.lanes
    end
  end
  local noPositions = #names == 1
  local tensionsIndex
  if chord then
    tensionsIndex = #names+1
    names[tensionsIndex] = tensionsLabel
  end
  if noPositions then names[#names+1] = "#No playable position fits" end
  local choice = menu(names)
  if choice == tensionsIndex then showChordTensions(chord) return end
  if choice == 0 or (choice ~= 1 and not options[choice]) then return end
  local map = {}
  for id, lane in pairs(s.assignments) do map[id] = lane end
  for _, note in ipairs(notes) do map[note.id] = options[choice] and options[choice][note.id] end
  if options[choice] then
    for _, note in ipairs(held) do if s.byId[note.id] then map[note.id] = note.lane end end
  end
  edit(choice == 1 and "Use automatic fingering" or "Set chord position",function()
    return r.GetSetMediaItemTakeInfo_String(s.take,stringsKey,encodeMap(map),true)
  end)
end

local function chooseGrid()
  local names = {(s.followArrangeGrid and "!" or "").."Follow arrange grid"}
  for i, step in ipairs(steps) do
    names[i+1] = (not s.followArrangeGrid and i == s.grid and "!" or "")..step[1]
  end
  local choice = menu(names)
  if choice == 0 then return end
  s.followArrangeGrid = choice == 1
  if not s.followArrangeGrid then s.grid = choice-1 end
  r.SetExtState(themeSection,"FollowArrangeGrid",s.followArrangeGrid and "1" or "0",true)
  updateArrangeGrid()
end
local function chooseLength()
  local names = {}
  for i, amount in ipairs(lengths) do names[i] = (i == s.length and "!" or "") .. amount[1] end
  local i = menu(names)
  if i == 0 then return end
  s.length = i
  local n = selected()
  if n and n.lane then changeNote(n,n.lane,n.pitch,n.start,lengths[i][2],"Set note length") end
end
local function chooseTuning()
  if not ready() then return end
  local names = {}
  for i, preset in ipairs(presets) do names[i] = preset[1] end
  names[#names+1] = "Custom..."
  local i = menu(names)
  if presets[i] then setTuning(presets[i][2]) end
  if i == #names then
    local ok, value = r.GetUserInputs("Custom guitar tuning (MIDI pitches)",6,
      "String 1 (highest),String 2,String 3,String 4,String 5,String 6 (lowest)",table.concat(s.tuning,","))
    if ok then
      local tuning = tuningFrom(value)
      if tuning then setTuning(tuning) else message("Enter six whole MIDI pitches from 0 to 103.") end
    end
  end
end
local function editDefaults()
  local ok, ret = r.GetUserInputs("New MIDI notes",2,"MIDI channel (1-16),Velocity (1-127)",(s.channel+1)..","..s.velocity)
  if not ok then return end
  local channel, velocity = ret:match("^%s*(%d+)%s*,%s*(%d+)%s*$")
  channel, velocity = tonumber(channel), tonumber(velocity)
  if channel and channel >= 1 and channel <= 16 and velocity >= 1 and velocity <= 127 then
    s.channel, s.velocity = channel-1, velocity
  else
    message("Use channel 1-16 and velocity 1-127.")
  end
end
local function transport()
  if r.GetPlayStateEx(s.project) & 1 ~= 0 then r.OnStopButtonEx(s.project)
  else r.OnPlayButtonEx(s.project) end
end
local function zoom(value, anchor)
  if not s.take then return end
  local l = s.layout
  if s.notation then
    s.zoom = clamp(value,8,512)
    s.scoreReveal = s.scoreVisible and s.scoreVisible[1] and s.scoreVisible[1].row.start or s.first
    return
  end
  local fraction = (anchor-s.origin)*s.zoom/l.width
  s.zoom = clamp(value, 8, 512)
  setOrigin(anchor - fraction*l.width/s.zoom)
end
local function useFit()
  s.zoom = clamp(s.layout.width/math.max(0.01,s.last-s.first),8,512)
  setOrigin(s.first)
  if s.notation then s.scoreScroll = 0 end
end
local toolbarGroups = {
  {{"transport",50},{"follow",56}},
  {{"notation",73},{"scoreScale",91},{"minus",24},{"plus",24},{"fit",32}},
  {{"grid",78},{"length",91},{"midi",48}},
  {{"tuning",60},{"fingering",80},{"position",70}},
  {{"spelling",42},{"theme",59}}
}
local emptyGroups = {
  {{"create",107}}, {{"notation",73},{"scoreScale",91}},
  {{"fingering",80}}, toolbarGroups[5]
}

local function toolbarLayout(width, hasTake)
  local slots, x, y = {},20,12
  local gap, groupGap, rowStep = 6,10,buttonHeight+6
  local right = width-20
  for _, group in ipairs(hasTake and toolbarGroups or emptyGroups) do
    local groupWidth = (#group-1)*gap
    for _, entry in ipairs(group) do groupWidth = groupWidth+entry[2] end
    if x > 20 then
      x = x+groupGap-gap
      if x+groupWidth > right then x,y=20,y+rowStep end
    end
    for _, entry in ipairs(group) do
      local id, w = entry[1],entry[2]
      if x > 20 and x+w > right then x,y=20,y+rowStep end
      slots[id] = {x=x,y=y,w=w}
      x=x+w+gap
    end
  end
  local takeX, takeY = x+groupGap-gap,y+4
  if hasTake and width-takeX < 110 then takeX,takeY=20,y+buttonHeight+5 end
  local bottom = math.max(y+buttonHeight+10,hasTake and takeY+23 or 0)
  return {slots=slots,bottom=bottom,takeX=takeX,takeY=takeY}
end

local function minHeight(header)
  return header.bottom+440+(s.notation and 105 or 0)
end

local function layout()
  local header = toolbarLayout(g.w,true)
  setFont(3)
  local _, stringHeight = measureText("Ag")
  local neckHeight = math.max(112,6*stringHeight+16)
  if s.notation then
    local overview = header.bottom+8
    local viewport, neck = overview+21, g.h-neckHeight-46
    local height = 114
    local ruler = viewport
    local chords = ruler+36
    local notation = chords+height
    local top = notation+109
    local left, right = 104, g.w-35
    return {header=header,left=left,right=right,width=math.max(8,right-left),overview=overview,viewport=viewport,
      ruler=ruler,chords=chords,chordHeight=height,
      notation=notation,top=top,row=14,tabEnd=top+84,extra=top+109,neck=neck,
      neckHeight=neckHeight,stringHeight=stringHeight,scale=s.scoreScale/100,systemHeight=top+123-ruler}
  end
  local chords = header.bottom+8
  local height = 110
  local notation = chords+height+62
  local top = notation
  local neck = g.h-neckHeight-46
  local row = math.min(49,math.max(9,math.floor((neck-top-33)/6)))
  local left = 72
  return {header=header,left=left, right=math.max(left+8,g.w-20), width=math.max(8,g.w-left-20), top=top,
          row=row, chords=chords, chordHeight=height,
          tabEnd=top+6*row, extra=top+6*row+25, ruler=notation-36, overview=notation-57,
          notation=notation, neck=neck, neckHeight=neckHeight, stringHeight=stringHeight}
end

local function buildScoreRows(l)
  local cache = s.scoreCache
  if cache and cache.project == s.project and cache.take == s.take and cache.version == s.version
     and cache.width == l.width and cache.zoom == s.zoom then return cache.rows end
  local rows, start = {}, s.first
  local target = l.width/s.zoom
  while start < s.last-epsilon do
    local _,_,barEnd = r.TimeMap_QNToMeasures(s.project,start+epsilon)
    local finish = math.min(barEnd,s.last)
    if finish <= start then finish = math.min(start+target,s.last) end
    while finish < s.last-epsilon do
      local _,_,nextEnd = r.TimeMap_QNToMeasures(s.project,finish+epsilon)
      if nextEnd <= finish or math.min(nextEnd,s.last)-start > target+epsilon then break end
      finish = math.min(nextEnd,s.last)
    end
    local scale = finish < s.last-epsilon and l.width/(finish-start)
                  or math.min(s.zoom,l.width/(finish-start))
    rows[#rows+1] = {start=start,finish=finish,zoom=scale}
    start = finish
  end
  s.scoreCache = {project=s.project,take=s.take,version=s.version,width=l.width,zoom=s.zoom,rows=rows}
  return rows
end

local function rowAt(rows, qn)
  local lo, hi = 1, #rows
  while lo <= hi do
    local mid = (lo+hi)//2
    local row = rows[mid]
    if qn < row.start then hi=mid-1
    elseif qn >= row.finish then lo=mid+1
    else return mid end
  end
end

local function scoreScrollLimit(l)
  return math.max(0,#s.scoreRows*l.systemHeight*l.scale-(l.neck-l.viewport-8))
end

local function clampScoreScroll(l, value)
  return clamp(value,0,scoreScrollLimit(l))
end

local function scorePointer(l)
  return {x=g.mouse_x/l.scale,y=l.viewport+(g.mouse_y-l.viewport)/l.scale}
end

local staffTop, staffBottom = 36,68

local function scoreGeometry(base, top, row)
  local l = {}
  for name, value in pairs(base) do l[name] = value end
  for _, name in ipairs({"ruler","chords","notation","top","tabEnd","extra"}) do
    l[name] = base[name]+top-base.ruler
  end
  l.right = base.right/base.scale
  l.width = l.right-l.left
  l.scoreEnd = row.finish
  return l
end

local function xOf(qn)
  return s.layout.left + (qn-s.origin)*s.zoom
end
local function qnAt(x)
  return s.origin + (x-s.layout.left)/s.zoom
end
local function drawRuler(l, viewEnd)
  if not s.notation then rect(l.left,l.ruler,l.width,36,"raised") end
  local _, a, b = r.TimeMap_QNToMeasures(s.project,s.origin)
  local i = 0
  local grid = s.arrangeGrid
  local step = grid and grid.step or steps[s.grid][2]
  local swing = grid and grid.swing or 0
  local endY = s.notation and l.tabEnd or l.extra
  s.scoreBars = {}
  while a < viewEnd and b > a and i < 512 do
    local mx = xOf(a)
    local index = r.TimeMap_QNToMeasures(s.project,a+epsilon)
    local _, _, _, numerator, signatureDenominator, tempo = r.TimeMap_GetMeasureInfo(s.project,index-1)
    if s.notation then s.scoreBars[#s.scoreBars+1] = {a=a,b=b,num=numerator,den=signatureDenominator,tempo=tempo} end
    local beat = 4 / math.max(1, signatureDenominator or 4)
    if mx >= l.left-0.01 then
      if s.notation then
        line(mx,l.ruler,mx,l.ruler+11,"muted")
        line(mx,l.notation+staffTop,mx,l.notation+staffBottom,"text")
        line(mx,l.top+l.row/2,mx,endY-l.row/2,"text")
        line(mx,l.notation+staffBottom,mx,l.top+l.row/2,"border")
      else
        line(mx,l.ruler,mx,endY,"stringBar")
      end
      if mx + 25 < l.right then
        local time = r.TimeMap2_QNToTime(s.project,a)
        local bar = r.format_timestr_pos(time,"",2):match("^[^.]+") or tostring(index)
        label(bar,mx+5,l.ruler+2,"text",1,l.right)
      end
    end
    for n = 1, math.min(128,math.ceil((b-a)/beat)-1) do
      local x = xOf(a+n*beat)
      if x >= l.left and x < l.right and a+n*beat < b-epsilon then
        line(x,l.ruler+22,x,s.notation and l.ruler+29 or endY,"beatLine")
        if beat*s.zoom >= 36 and x+19 < l.right then label(tostring(n+1),x+3,l.ruler+17,"muted",3) end
      end
    end
    if not (grid and grid.bars) and step*s.zoom >= 10 then
      for n = 1, math.min(256,math.ceil((b-a)/step-swing)) do
        local position = gridPoint(a,step,swing,n)
        if position >= b-epsilon then break end
        local x = xOf(position)
        if x >= l.left and x < l.right then
          line(x,l.ruler+30,x,s.notation and l.ruler+36 or l.top,"muted")
        end
      end
    end
    i = i + 1
    a,b = b,select(3,r.TimeMap_QNToMeasures(s.project,b+epsilon))
  end
  if not s.notation then line(l.left,l.top,l.right,l.top,"border") end
end
local function rootMark(x,y,radius,filled,ink)
  color(ink or "root")
  if filled then
    x, y, radius = x*renderScale,pixelY(y),radius*renderScale
    g.triangle(x,y-radius,x+radius,y,x,y+radius,x-radius,y)
  else
    paintLine(x,y-radius,x+radius,y,1)
    paintLine(x+radius,y,x,y+radius,1)
    paintLine(x,y+radius,x-radius,y,1)
    paintLine(x-radius,y,x,y-radius,1)
  end
end

local function drawChordBox(chord, x, y, w, h, active)
  local paper = s.notation and "raised" or "fretboard"
  local wire = s.notation and "muted" or "fretWire"
  local mark = s.notation and "text" or "teal"
  local rootInk = s.notation and "text" or "root"
  if not s.notation then
    rect(x,y,w,h,"raised")
    rect(x,y,w,h,active and "teal" or "border",false)
  end
  setFont(1)
  local titleWidth = measureText(chord.name)
  local font = titleWidth <= w-12 and 1 or 3
  setFont(font)
  titleWidth = measureText(chord.name)
  label(chord.name,x+math.max(6,(w-titleWidth)/2),y+2,"text",font,x+w-6)

  if s.notation and active then
    local half = math.min(w-12,titleWidth)/2
    line(x+w/2-half,y+18,x+w/2+half,y+18,"text")
  end
  local inset = s.notation and 25 or 33
  local gx, gy, spacing, depth = x+inset, y+32, (w-inset-12)/5, h-(s.notation and 41 or 47)
  local fretH = depth/chord.rows
  if not s.notation then rect(gx,gy,5*spacing+1,depth+1,paper) end
  for row = 1, chord.rows do
    local fret = chord.base+row-1
    local centerY = gy+(row-0.5)*fretH
    if fret == 12 or fret == 24 then
      color(s.notation and "border" or "inlay")
      paintCircle(gx+spacing*1.5,centerY,math.min(2.3,fretH*0.3),1,1)
      paintCircle(gx+spacing*3.5,centerY,math.min(2.3,fretH*0.3),1,1)
    elseif fret == 3 or fret == 5 or fret == 7 or fret == 9
        or fret == 15 or fret == 17 or fret == 19 or fret == 21 then
      color(s.notation and "border" or "inlay")
      paintCircle(gx+spacing*2.5,centerY,math.min(2.3,fretH*0.3),1,1)
    end
    if row == 1 or fretH >= 11 then
      label(tostring(fret)..(row == 1 and "fr" or ""),x+4,centerY-7,"text",3,gx-1)
    end
  end
  for column = 0, 5 do
    local sx = gx+column*spacing
    line(sx,gy,sx,gy+depth,wire)
  end
  for row = 0, chord.rows do
    line(gx,gy+row*fretH,gx+5*spacing,gy+row*fretH,wire)
  end
  if chord.base == 1 then rect(gx,gy,5*spacing+1,2,wire) end

  for column = 0, 5 do
    local lane = s.leftHanded and column+1 or 6-column
    local sx = gx+column*spacing
    local fret = chord.frets[lane]
    if fret == nil then
      line(sx-2,gy-9,sx+2,gy-5,"muted")
      line(sx+2,gy-9,sx-2,gy-5,"muted")
    elseif fret == 0 then
      if chord.roots[lane] then rootMark(sx,gy-7,4,false,rootInk)
      else
        color("text")
        paintCircle(sx,gy-7,3,0,1)
      end
    else
      local sy = gy+(fret-chord.base+0.5)*fretH
      local radius = math.min(math.max(4.5,w/19),fretH*0.44,spacing*0.42)
      color(paper)
      paintCircle(sx,sy,radius+0.7,1,1)
      if chord.roots[lane] then rootMark(sx,sy,radius,true,rootInk)
      else
        color(mark)
        paintCircle(sx,sy,radius,1,1)
      end
    end
  end
  if chord.unplaced > 0 then
    label(chord.unplaced.." unplaced",x+5,y+h-14,s.notation and "muted" or "amber",3,x+w-4)
  end
end

local function drawChords(l, viewEnd)
  local right = l.pageRight or l.right
  local width = right-l.left
  local marker = l.chords+l.chordHeight-8
  local header = s.notation and 18 or 0
  local top = l.chords+header
  local boxH = l.chordHeight-(s.notation and 6 or 12)-header
  local boxW = math.min(width,s.notation and 90 or 108)
  if not s.notation then
    rect(20,l.chords,right-20,l.chordHeight,"panel")
    label("Chords",24,top+3,"muted",3,l.left)
    rootMark(29,top+32,4,true)
    label("Root",37,top+24,"muted",3,l.left)
    line(l.left,marker+3,right,marker+3,"border")
  end
  s.chordHits, s.chordMarkers = {}, {}
  local visible = s.chordMarkers
  local first, last = math.max(s.first,s.origin), math.min(s.last,viewEnd)
  if s.notation then
    local nextX = l.left
    for _, section in ipairs(s.sections) do
      if section.qn >= first-epsilon and section.qn < last then
        local x = math.max(nextX,xOf(section.qn))
        if x < right-14 then
          label(section.name,x+3,l.chords+1,"text",3,right)
          setFont(3)
          nextX = x+measureText(section.name)+13
        end
      end
    end
  end
  local firstPPQ, lastPPQ
  if s.period then
    firstPPQ = r.MIDI_GetPPQPosFromProjQN(s.take,first)
    lastPPQ = r.MIDI_GetPPQPosFromProjQN(s.take,last)
  end
  local function add(chord, qn, rep)
    if qn >= first-epsilon and qn < last-epsilon then
      visible[#visible+1] = {chord=chord, qn=qn, rep=rep, anchor=clamp(xOf(qn),l.left,right-1)}
    end
  end
  for _, chord in ipairs(s.chords) do
    if s.period then
      local start = math.ceil((firstPPQ-chord.a-epsilon)/s.period)
      local finish = math.ceil((lastPPQ-chord.a-epsilon)/s.period)-1
      for rep = start, math.min(finish,start+255) do
        add(chord,r.MIDI_GetProjQNFromPPQPos(s.take,chord.a+rep*s.period),rep)
      end
    else
      add(chord,chord.start,0)
    end
  end
  table.sort(visible,function(a,b) return a.qn<b.qn end)
  local hoverMarker, nearest = nil, 9
  if hover(l.left-4,marker-2,width+4,14) then
    local mx = mousePosition()
    for _, event in ipairs(visible) do
      local distance = math.abs(mx-event.anchor)
      if distance < nearest then hoverMarker, nearest = event, distance end
    end
  end
  s.hoverChord = hoverMarker

  local note, selectedEvent = selected(), nil
  if not s.notation and note and note.lane and not note.muted then
    for _, event in ipairs(visible) do
      if event.rep == s.repeatNumber then
        local onset = event.chord.a
        if onset == note.a then
          selectedEvent = event
          break
        elseif not selectedEvent and note.a < onset and note.b > onset+epsilon then
          selectedEvent = event
        end
      end
    end
  end

  local occupied, placed = l.left-6, {}
  local function show(event, x, active)
    active = active or event == selectedEvent or (s.activeChord == event.chord and s.activeRep == event.rep)
      or (not s.playQN and note and note.a == event.chord.a and s.repeatNumber == event.rep)
    drawChordBox(event.chord,x,top,boxW,boxH,active)
    if s.notation then
      local center = x+(boxW+13)/2
      if math.abs(center-event.anchor)>21 then
        local start = top+boxH-8
        line(center,start,event.anchor,marker+1,"border")
      end
    else
      line(clamp(event.anchor,x+2,x+boxW-2),top+boxH,
           event.anchor,marker,active and "teal" or "muted")
    end
    s.chordHits[#s.chordHits+1] = {event=event, x=x, y=top, w=boxW, h=boxH}
  end
  for _, event in ipairs(visible) do
    if s.notation then
      local active = event == hoverMarker or (s.activeChord == event.chord and s.activeRep == event.rep)
      rect(event.anchor,marker+1,active and 2 or 1,active and 6 or 3,active and "text" or "border")
    else
      rect(event.anchor-1,marker,3,8,event == hoverMarker and "amber" or "teal")
    end
    local x = clamp(event.anchor-boxW/2,l.left,right-boxW)
    if s.notation then
      placed[#placed+1] = {event=event,x=x}
    else
      x = math.max(x,occupied+6)
      if x <= right-boxW and x <= event.anchor+6 then
        placed[#placed+1] = {event=event,x=x}
        occupied, event.shown = x+boxW, true
      end
    end
  end
  if s.notation then
    local pitch = math.min(boxW-12,(width-boxW)/math.max(1,#placed-1))
    -- Keep the natural spacing when it fits, then pull a crowded group back
    -- from the right edge without discarding its later chord changes.
    for i = 2,#placed do placed[i].x = math.max(placed[i].x,placed[i-1].x+pitch) end
    local limit = right-boxW
    for i = #placed,1,-1 do
      placed[i].x = math.min(placed[i].x,limit)
      limit = placed[i].x-pitch
    end
    local hovered
    for _, slot in ipairs(placed) do
      if slot.event == hoverMarker then hovered = slot
      else show(slot.event,slot.x,false) end
    end
    if hovered then
      if pitch < boxW-18 then rect(hovered.x,top,boxW,boxH,"raised") end
      show(hovered.event,hovered.x,true)
    end
    return
  end
  local preview = hoverMarker and not hoverMarker.shown and hoverMarker
    or (selectedEvent and not selectedEvent.shown and selectedEvent)
  for _, slot in ipairs(placed) do show(slot.event,slot.x,slot.event == hoverMarker) end
  if preview then
    show(preview,clamp(preview.anchor-boxW/2,l.left,right-boxW),true)
  end
end

local function visibleNotes(viewEnd, visit)
  local first, last = math.max(s.first,s.origin), math.min(s.last,viewEnd)
  local ppqFirst, ppqLast
  if s.period then
    ppqFirst = r.MIDI_GetPPQPosFromProjQN(s.take,first)
    ppqLast = r.MIDI_GetPPQPosFromProjQN(s.take,last)
  end
  for _, note in ipairs(s.notes) do
    if s.period then
      local firstRep = math.floor((ppqFirst-note.b)/s.period)+1
      local lastRep = math.ceil((ppqLast-note.a)/s.period)-1
      for rep = firstRep, math.min(lastRep,firstRep+255) do
        local offset = rep*s.period
        visit(note,r.MIDI_GetProjQNFromPPQPos(s.take,note.a+offset),r.MIDI_GetProjQNFromPPQPos(s.take,note.b+offset),rep)
      end
    elseif note.finish > first and note.start < last then
      visit(note,note.start,note.finish,0)
    end
  end
end

local function drawNotes(l, viewEnd)
  s.hits = {}
  local span = s.last-s.first
  local cropEnd = math.min(s.last, viewEnd)
  local function draw(n, start, finish, repetition)
    if finish <= math.max(s.first,s.origin) or start >= cropEnd then return end
    local x = xOf(start)
    local shownStart = math.max(l.left,x)
    local shownEnd = math.min(l.right,xOf(math.min(s.last,finish)))
    local clipped = start < s.first-epsilon or x < l.left-0.1
    local y = n.lane and l.top+(n.lane-0.5)*l.row or l.tabEnd+12
    local picked = s.noteId == n.id and s.repeatNumber == repetition
    local highContrast = not s.notation or basePalette ~= palettes.Dark
    local ink = picked and "ink" or (n.lane and "noteInk" or "amber")
    local bg = picked and "teal" or (n.muted and "mutedFill" or "noteFill")
    if highContrast and not picked and not n.lane then bg = "fretboard" end
    local caption = n.lane and tostring(n.pitch-s.tuning[n.lane]) or noteName(n.pitch,n.a)
    local boxW = math.min(l.right-shownStart,n.lane and (highContrast and 25 or 22) or (highContrast and 42 or 35))
    local boxH = math.min(highContrast and 23 or 21,l.row-2)
    if s.notation and n.lane then
      local center = x+12
      if not clipped and center <= l.right-9 then
        setFont(3)
        local tw, th = measureText(caption)
        local width, height = tw+6, math.min(16,l.row+1)
        rect(center-width/2,y-height/2,width,height,picked and "tealShade" or "raised")
        if picked then rect(center-width/2,y-height/2,width,height,"teal",false) end
        label(caption,center-tw/2,y-th/2,n.muted and "muted" or "text",3,l.right)
        s.hits[#s.hits+1] = {x=center-width/2,y=y-height/2,w=width,h=height,n=n,rep=repetition,qn=start}
      end
      return
    end
    local tail = n.muted and "mutedTail" or (highContrast and picked and "teal" or "noteTail")
    rect(shownStart,y+boxH/2-2,shownEnd-shownStart,highContrast and 5 or 4,tail)
    if not clipped and boxW >= 13 then
      rect(shownStart,y-boxH/2,boxW,boxH,bg)
      if highContrast and not picked and not n.lane then rect(shownStart,y-boxH/2,boxW,boxH,"mutedTail",false) end
      if boxH >= 13 then
        local font = highContrast and boxH >= 17 and 4 or 3
        setFont(font)
        local tw, th = measureText(caption)
        label(caption,shownStart+math.max(2,(boxW-tw)/2),y-th/2,ink,font,shownStart+boxW)
      end
    end
    local width = math.max(shownEnd-shownStart, clipped and 0 or boxW)
    s.hits[#s.hits+1] = {x=shownStart,y=y-boxH/2,w=width,h=boxH,n=n,rep=repetition,qn=start}
  end
  visibleNotes(viewEnd,draw)
  for _, n in ipairs(s.notes) do
    if not s.notation and span > 0 and n.finish > s.first and n.start < s.last then
      local px = l.left + clamp((n.start-s.first)/span,0,1)*l.width
      rect(px,l.overview+5,1,6,"muted")
    end
  end
end

local function scoreRests(l, bars, intervals, bottom, viewEnd)
  table.sort(intervals,function(a,b) return a[1]<b[1] end)
  local merged = {}
  for _, interval in ipairs(intervals) do
    local prior = merged[#merged]
    if prior and prior[2]+epsilon >= interval[1] then
      prior[2] = math.max(prior[2],interval[2])
    else
      merged[#merged+1] = interval
    end
  end
  local function rest(x, value)
    local y = bottom-16
    if value >= 4 then
      rect(x-6,y,12,4,"text")
    elseif value >= 2 then
      rect(x-6,y-4,12,4,"text")
    elseif value >= 1 then
      line(x-2,y-10,x+3,y-5,"text")
      line(x+3,y-5,x-2,y+2,"text")
      line(x-2,y+2,x+3,y+7,"text")
      line(x+3,y+7,x-2,y+5,"text")
      line(x-2,y+5,x,y+11,"text")
    else
      local flags = value >= 0.5 and 1 or (value >= 0.25 and 2 or 3)
      local top = y-5-(flags-1)*3
      line(x+4,top,x-1,y+8,"text")
      color("text")
      for flag = 0, flags-1 do
        local fy = top+flag*5
        paintCircle(x-2,fy,1.8,1,1)
        paintLine(x-2,fy+1,x+3,fy+1,1)
      end
    end
  end
  local function gap(a,b,bar)
    if b-a < 0.249 or (b-a)*s.zoom < 12 then return end
    if math.abs(a-bar.a)<epsilon and math.abs(b-bar.b)<epsilon then
      rest(xOf((a+b)/2),4)
      return
    end
    while b-a >= 0.249 do
      local value = 0.25
      for _, candidate in ipairs({4,2,1,0.5,0.25}) do
        local position = (a-bar.a)/candidate
        if candidate <= b-a+epsilon and math.abs(position-tick(position))<0.02 then
          value = candidate
          break
        end
      end
      if value*s.zoom>=12 then rest(xOf(a+value/2),value) end
      a = a+value
    end
  end
  local i = 1
  for _, bar in ipairs(bars) do
    local a,b = math.max(bar.a,s.first,s.origin),math.min(bar.b,s.last,viewEnd)
    while merged[i] and merged[i][2]<=a+epsilon do i=i+1 end
    local at, nextIndex = a,i
    while merged[nextIndex] and merged[nextIndex][1]<b-epsilon do
      local interval = merged[nextIndex]
      gap(at,math.min(b,interval[1]),bar)
      at = math.max(at,interval[2])
      nextIndex = nextIndex+1
    end
    gap(at,b,bar)
  end
end

local function drawScoreStems(l, stems, bottom)
  table.sort(stems,function(a,b) return a.start<b.start or (a.start==b.start and a.length<b.length) end)
  local function flags(length)
    return length<=0.16 and 3 or (length<=0.34 and 2 or (length<=0.74 and 1 or 0))
  end
  local function beatAt(qn)
    local index,a = r.TimeMap_QNToMeasures(s.project,qn+epsilon)
    local _,_,_,num,den = r.TimeMap_GetMeasureInfo(s.project,index-1)
    local unit = 4/math.max(1,den)
    if den == 8 and num >= 6 and num%3==0 then unit=unit*3 end
    return index, math.floor((qn-a+epsilon)/unit)
  end
  local function stemLine(stem,up,tip)
    local x = stem.x+(up and 5 or -5)
    line(x,up and stem.low or stem.high,x,tip,stem.ink)
    return x
  end
  local i=1
  while i<=#stems do
    local first=stems[i]
    local j=i
    if flags(first.length)>0 then
      local bar, beat = beatAt(first.start)
      while stems[j+1] do
        local current, nextStem = stems[j], stems[j+1]
        if flags(nextStem.length)==0 or math.abs(current.start+current.length-nextStem.start)>0.012
           or nextStem.x-current.x<9 then break end
        local nextBar,nextBeat=beatAt(nextStem.start)
        if nextBar~=bar or nextBeat~=beat then break end
        j=j+1
      end
    end
    local high,low=first.high,first.low
    for k=i+1,j do high,low=math.min(high,stems[k].high),math.max(low,stems[k].low) end
    local up=(high+low)/2>bottom-16
    local direction=up and 1 or -1
    local tip=up and math.max(l.notation+3,high-22) or math.min(l.top-4,low+22)
    local startX=stemLine(first,up,tip)
    if j==i then
      for flag=0,flags(first.length)-1 do
        local y=tip+direction*flag*5
        line(startX,y,startX+6,y+direction*6,first.ink)
        line(startX+6,y+direction*6,startX+7,y+direction*9,first.ink)
      end
    else
      local finishX=startX
      for k=i+1,j do finishX=stemLine(stems[k],up,tip) end
      rect(startX,tip-1,finishX-startX+1,3,first.ink)
      for k=i,j do
        local stem=stems[k]
        local x=stem.x+(up and 5 or -5)
        for level=2,flags(stem.length) do
          local y=tip+direction*(level-1)*5
          if k<j and flags(stems[k+1].length)>=level then
            rect(x,y-1,stems[k+1].x-stem.x+1,2,stem.ink)
          elseif k==i or flags(stems[k-1].length)<level then
            rect(k==j and x-5 or x,y-1,6,2,stem.ink)
          end
        end
      end
    end
    i=j+1
  end
end

local function drawNotation(l, viewEnd)
  s.staffHits = {}
  if not s.notation then return end
  local bottom = l.notation+staffBottom
  local step = 4
  local first = s.scoreBars[1]
  if first then
    label("Tempo "..string.format("%.0f",first.tempo),25,l.notation+2,"muted",3,l.left-3)
    label(tostring(first.num),l.left-27,bottom-35,"text",1,l.left-4)
    label(tostring(first.den),l.left-27,bottom-19,"text",1,l.left-4)
  end
  label("𝄞",34,bottom-49,"text",5,l.left-29)
  label("8",43,bottom+4,"muted",3,l.left-29)
  local prior = first
  for i=2,#s.scoreBars do
    local bar=s.scoreBars[i]
    local x=xOf(bar.a)
    if (bar.num~=prior.num or bar.den~=prior.den) and x+40<l.right then
      label(bar.num.."/"..bar.den,x+3,l.notation+9,"text",3,l.right)
    end
    prior=bar
  end
  for pitchStep = 0, 8, 2 do
    local y = bottom-pitchStep*step
    line(l.left,y,l.right,y,"tabLine")
  end
  local accidentals, stems, orderedStems, intervals, ties = {}, {}, {}, {}, {}
  local function drawHead(n,start,finish,rep,incoming,outgoing)
    local x = xOf(start)+12
    if x > l.right-10 then return end
    local _, staffDegree, accidental = spelledPitch(n.pitch+12,n.a)
    local degree = staffDegree-37
    local y = bottom-degree*step
    local picked = s.noteId == n.id and s.repeatNumber == rep
    local ink = picked and "teal" or (n.muted and "muted" or "text")
    if y < l.notation+3 or y > l.top-7 then
      label(noteName(n.pitch,n.a),x-8,clamp(y-8,l.notation,l.top-16),ink,3,l.right)
    else
      for ledger = -2, math.max(degree,-8), -2 do
        line(x-8,bottom-ledger*step,x+8,bottom-ledger*step,"tabLine")
      end
      for ledger = 10, math.min(degree,math.floor((bottom-l.notation-3)/step)), 2 do
        line(x-8,bottom-ledger*step,x+8,bottom-ledger*step,"tabLine")
      end
      local measure = r.TimeMap_QNToMeasures(s.project,start+epsilon)
      local key = measure .. ":" .. degree
      if not incoming and accidental ~= accidentals[key] then
        label(accidental or "♮",x-14,y-8,ink,3,x-5)
      end
      if not incoming then accidentals[key] = accidental end
      local length = finish-start
      local open = length >= 1.75
      local height = (open and 3 or 3.5)*renderScale
      local px, py = x*renderScale,tick(pixelY(y))
      local rows = math.floor(height)
      color(ink)
      for dy = -rows, rows do
        local width = 5*renderScale*math.sqrt(math.max(0,1-(dy/height)^2))
        g.line(px-width,py+dy,px+width,py+dy,1)
      end
      if open then
        color("raised")
        local inner = math.floor(renderScale)
        local width = 2*renderScale
        for dy = -inner, inner do g.line(px-width,py+dy,px+width,py+dy,1) end
      end
      if length < 3.5 then
        local stemKey = string.format("%.6f:%.5f",start,length)
        local stem = stems[stemKey]
        if stem then
          stem.high, stem.low = math.min(stem.high,y), math.max(stem.low,y)
          if picked then stem.ink = ink end
        else
          stem = {x=x, high=y, low=y, ink=ink, length=length, start=start}
          stems[stemKey] = stem
          orderedStems[#orderedStems+1] = stem
        end
      end
      for _, base in ipairs({0.125,0.25,0.5,1,2,4}) do
        if math.abs(length-base*1.5)<0.015 then
          color(ink)
          paintCircle(x+9,y,1.35,1,1)
          break
        end
      end
    end
    s.staffHits[#s.staffHits+1] = {n=n,qn=start,rep=rep,x=x,y=clamp(y,l.notation+3,l.top-7)}
    if y >= l.notation+3 and y <= l.top-7 then
      if incoming and start <= s.origin+epsilon then
        ties[#ties+1] = {a=l.left,b=x-5,y=y,ink=ink}
      end
      if outgoing then
        local stop = math.min(l.right-1,xOf(finish)+(finish < viewEnd-epsilon and 8 or 0))
        ties[#ties+1] = {a=x+4,b=stop,y=y,ink=ink}
      end
    end
  end
  visibleNotes(viewEnd,function(n,start,finish,rep)
    if not n.muted then intervals[#intervals+1] = {start,finish} end
    local left = math.max(s.first,s.origin)
    local right = math.min(s.last,viewEnd)
    local segment = math.max(start,left)
    if segment > start+epsilon and not l.scoreEnd then return end
    while segment < finish-epsilon and segment < right-epsilon do
      local _,_,barEnd = r.TimeMap_QNToMeasures(s.project,segment+epsilon)
      if barEnd <= segment+epsilon then break end
      local cutoff = math.min(finish,barEnd)
      drawHead(n,segment,cutoff,rep,segment>start+epsilon,finish>cutoff+epsilon)
      segment = cutoff
    end
  end)
  for _, tie in ipairs(ties) do
    local width = tie.b-tie.a
    if width >= 6 then
      local span = math.min(width,46)
      local a = width > span and tie.a+(width-span)/2 or tie.a
      local above = tie.y < bottom-16
      local direction = above and -1 or 1
      local y = clamp(tie.y+direction*4,l.notation+5,l.top-6)
      local depth = math.min(5,span/5,above and y-l.notation-1 or l.top-y-1)
      color(tie.ink)
      for i=0,7 do
        local x1,x2 = i/8,(i+1)/8
        paintLine(a+x1*span,y+direction*4*depth*x1*(1-x1),a+x2*span,y+direction*4*depth*x2*(1-x2),1)
      end
    end
  end
  scoreRests(l,s.scoreBars,intervals,bottom,viewEnd)
  drawScoreStems(l,orderedStems,bottom)
end

local function soundingAt(qn)
  local dots, group, chord, chordRep, latest = {}, {}, nil, 0, -math.huge
  local latestPPQ
  if not qn or qn < s.first-epsilon or qn >= s.last-epsilon then return dots end
  local ppq = r.MIDI_GetPPQPosFromProjQN(s.take,qn)
  for _, note in ipairs(s.notes) do
    local rep = s.period and math.floor((ppq-note.a+epsilon)/s.period) or 0
    local offset = s.period and rep*s.period or 0
    local onset = note.a+offset
    if not note.muted and ppq >= onset-epsilon and ppq < note.b+offset-epsilon then
      group[#group+1] = note
      if onset > latest then chord, chordRep, latest, latestPPQ = s.chordAt[note.a], rep, onset, note.a end
    end
  end
  local name, root
  if #group >= 2 then name, root = chordName(group,latestPPQ) else chord = nil end
  for _, note in ipairs(group) do
    if note.lane then
      dots[#dots+1] = {id=note.id, lane=note.lane, fret=note.pitch-s.tuning[note.lane], root=note.pitch%12 == root}
    end
  end
  return dots, chord, chordRep, name
end

local function neckGeometry(l)
  local nut, last = l.left+25,l.right-14
  local row = l.stringHeight
  return nut,last,(last-nut)/fretMax,row,l.neck+row+8
end

local function neckX(l, x)
  return s.leftHanded and l.right+20-x or x
end

local function neckCell(l)
  local nut,last,spacing,row,sy = neckGeometry(l)
  local x,y = neckX(l,g.mouse_x),g.mouse_y
  if x < nut-20 or x >= last or y < sy-row/2 or y >= sy+5.5*row then return end
  return 1+tick((y-sy)/row),clamp(1+math.floor((x-nut)/spacing),0,fretMax)
end

local function drawNeck(l)
  local y = l.neck
  rect(20,y,l.right-20,l.neckHeight,"panel")
  rect(20,y,l.right-20,l.neckHeight,"border",false)
  local nut,last,spacing,row,sy = neckGeometry(l)
  local depth = 5*row+10
  local function sideLabel(value,x,labelY,right)
    if s.leftHanded then
      setFont(3)
      local width = math.min(measureText(value),right-x)
      right = neckX(l,x)
      x = right-width
    end
    label(value,x,labelY,"text",3,right)
  end
  if s.soundingName then sideLabel(s.soundingName,28,y+3,nut-19) end
  local boardLeft = s.leftHanded and neckX(l,last) or nut
  local boardRight = boardLeft+last-nut
  rect(boardLeft,sy-5,last-nut,depth,"fretboard")
  for fret = 0, fretMax do
    local at = nut+fret*spacing
    local wire = neckX(l,at)
    line(wire,sy-5,wire,sy+5*row+5,"fretWire")
    if fret == 0 or fret == 3 or fret == 5 or fret == 7 or fret == 9 or fret == 12
        or fret == 15 or fret == 17 or fret == 19 or fret == 21 or fret == 24 then
      local center = neckX(l,fret == 0 and nut-10 or at-spacing/2)
      if spacing >= 17 or fret == 0 or fret == 12 or fret == 24 then
        setFont(3)
        local textWidth = measureText(tostring(fret))
        label(tostring(fret),center-textWidth/2,y+3,"muted",3,l.right-4)
      end
      if fret > 0 then
        color("inlay")
        if fret == 12 or fret == 24 then
          paintCircle(center,sy+1.5*row,2.5,1,1)
          paintCircle(center,sy+3.5*row,2.5,1,1)
        else
          paintCircle(center,sy+2.5*row,2.5,1,1)
        end
      end
    end
  end
  rect(neckX(l,nut)-1,sy-5,3,depth,"fretWire")
  for lane = 1, 6 do
    local lineY = sy+(lane-1)*row
    sideLabel(noteName(s.tuning[lane]),30,lineY-row/2,l.left-1)
    line(boardLeft,lineY,boardRight,lineY,"fretWire")
  end
  local function fretX(fret)
    return neckX(l,fret == 0 and nut-10 or nut+(fret-0.5)*spacing)
  end
  local radius = math.min(5.2,math.max(3,spacing*0.32))
  for _, note in ipairs(s.neckNotes) do
    local lineY, sx = sy+(note.lane-1)*row,fretX(note.fret)
    if note.id == s.noteId then
      color("text")
      paintCircle(sx,lineY,radius+1.5,0,1)
    end
    if note.root then rootMark(sx,lineY,radius,note.fret > 0)
    else
      color("teal")
      paintCircle(sx,lineY,radius,note.fret > 0 and 1 or 0,1)
    end
  end
  if s.neckDrag and g.mouse_cap & 1 ~= 0 then
    local lane,fret = neckCell(l)
    if lane and (lane ~= s.neckDrag.lane or fret ~= s.neckDrag.fret) then
      color("text")
      paintCircle(fretX(fret),sy+(lane-1)*row,radius+1.5,0,1)
    end
  end
end

local function drawSystem(l, viewEnd, editQN)
  drawChords(l,viewEnd)
  if not s.notation then rect(20,l.ruler,l.left-20,36,"panel") end
  label("Bar / beat",23,l.ruler+10,"muted",3)
  for lane = 1, 6 do
    local y = l.top+(lane-1)*l.row
    rect(20,y,l.right-20,l.row,s.notation and "raised" or (lane%2==0 and "panel" or "background"))
    local center = y+l.row/2
    local chosen = s.string == lane
    if s.notation then
      label(tostring(lane),25,center-8,chosen and "teal" or "muted",3)
      label(noteName(s.tuning[lane]),41,center-8,"text",3)
      line(l.left,center,l.right,center,"muted")
    else
      if chosen then rect(20,y,l.left-20,l.row,"tealShade") end
      local railY = tick(center)
      local opacity = chosen and 1 or 0.85
      color("stringRail",opacity)
      g.rect(l.left,railY,l.width,1,1)
      -- Blend the edge pixels so each string has a distinct apparent width.
      local halfGauge = (lane-1)*0.4
      for edge = 1, 2 do
        local coverage = clamp(halfGauge-edge+1,0,1)
        if coverage > epsilon then
          color("stringRail",opacity*coverage)
          g.rect(l.left,railY-edge,l.width,1,1)
          g.rect(l.left,railY+edge,l.width,1,1)
        end
      end
      if l.row >= 14 then
        local pitch = noteName(s.tuning[lane])
        local font = l.row >= 18 and 4 or 3
        setFont(font)
        local tw, th = measureText(pitch)
        if tw > l.left-38 then
          font = 3
          setFont(font)
          tw, th = measureText(pitch)
        end
        setFont(3)
        local _, numberHeight = measureText(tostring(lane))
        label(tostring(lane),25,center-numberHeight/2,chosen and "teal" or "muted",3)
        label(pitch,math.max(36,l.left-tw-7),center-th/2,chosen and "teal" or "text",font,l.left-3)
      end
    end
  end
  rect(20,l.tabEnd,l.right-20,25,"raised")
  if s.hasUnplaced or not s.notation then label("Unplaced",24,l.tabEnd+4,"amber",3) end
  if s.notation then rect(20,l.notation,l.right-20,l.top-l.notation,"raised") end
  drawRuler(l, viewEnd)
  drawNotation(l,viewEnd)
  if viewEnd > s.last then
    local x = xOf(s.last)
    rect(x,l.top,l.right-x,l.extra-l.top,"panel")
    line(x,l.ruler,x,l.extra,"stringBar")
  end
  if l.scoreEnd then
    line(l.right,l.notation+staffTop,l.right,l.notation+staffBottom,"text")
    line(l.right,l.top+l.row/2,l.right,l.tabEnd-l.row/2,"text")
  end
  drawNotes(l, viewEnd)

  local cursorX = xOf(s.cursor)
  if cursorX >= l.left-0.01 and cursorX < l.right and (not s.notation or not selected() or s.buffer ~= "") then
    local y = l.top+(s.string-1)*l.row
    local step = advanceGrid(s.cursor,1)-s.cursor
    local w = math.min(l.right-cursorX, math.max(11,step*s.zoom))
    local offset = math.max(cursorX,l.left)
    rect(offset,y,w,l.row,"teal",false)
    if s.buffer ~= "" then
      rect(offset,y+2,math.min(26,l.right-offset),l.row-4,"teal")
      label(s.buffer,offset+4,y+(l.row-16)/2,"ink",3,l.right)
    end
  end
  local cursor = xOf(editQN)
  if (not l.scoreEnd or editQN < l.scoreEnd) and cursor >= l.left and cursor <= l.right then line(cursor,l.ruler,cursor,l.extra,"muted") end
  if s.playQN then
    local play = xOf(s.playQN)
    if (not l.scoreEnd or s.playQN < l.scoreEnd) and play >= l.left and play <= l.right then line(play,l.ruler,play,l.extra,"teal") end
  end

end

local function drawScore(l, editQN)
  s.scoreRows = buildScoreRows(l)
  local page = l.neck-l.viewport-8
  local maximum = scoreScrollLimit(l)
  local rowHeight = l.systemHeight*l.scale
  local scroll = clampScoreScroll(l,s.scoreScroll or 0)
  local qn = s.scoreReveal or (s.follow and s.playQN)
  local index = qn and rowAt(s.scoreRows,qn)
  if index and not s.scoreDrag then
    local top = (index-1)*rowHeight
    if top < scroll or top+math.min(rowHeight-15,page) > scroll+page then
      scroll = clampScoreScroll(l,top)
    end
  end
  s.scoreScroll, s.scoreReveal = scroll, nil
  s.scoreVisible = {}

  -- Draw at the display resolution. The image buffer clips the scrolling score.
  local dest = g.dest
  local bufferWidth, bufferHeight = g.w,l.viewport+page
  local w,h = g.getimgdim(10)
  if w ~= bufferWidth or h ~= bufferHeight then g.setimgdim(10,bufferWidth,bufferHeight) end
  if l.scale ~= 1 and loadedScoreScale ~= l.scale then
    loadFonts(l.scale,#fonts)
    loadedScoreScale = l.scale
  end
  g.dest = 10
  rect(0,l.viewport,bufferWidth,page,"background")
  rect(20*l.scale,l.viewport,l.right-20*l.scale,page,"raised")
  renderScale, renderOffsetY = l.scale,l.viewport*(1-l.scale)
  if hover(20,l.viewport,l.right-20,page) then s.scorePointer = scorePointer(l) end
  local originalOrigin, originalZoom = s.origin,s.zoom
  local first = math.floor(scroll/rowHeight)+1
  local last = math.min(#s.scoreRows,math.floor((scroll+page)/rowHeight)+1)
  local staffOffset = (l.notation-l.ruler+staffTop+8)*l.scale
  if last > first and (last-1)*rowHeight+staffOffset > scroll+page then last = last-1 end
  for i = first, last do
    local row = s.scoreRows[i]
    local top = l.viewport+((i-1)*rowHeight-scroll)/l.scale
    local geometry = scoreGeometry(l,top,row)
    local rowZoom = row.zoom*geometry.width/l.width
    geometry.pageRight = geometry.right
    geometry.width = math.min(geometry.width,(row.finish-row.start)*rowZoom)
    geometry.right = geometry.left+geometry.width
    s.layout, s.origin, s.zoom = geometry,row.start,rowZoom
    drawSystem(geometry,row.finish,editQN)
    s.scoreVisible[#s.scoreVisible+1] = {
      row=row, zoom=rowZoom, layout=geometry, hits=s.hits, staffHits=s.staffHits,
      chordHits=s.chordHits, hoverChord=s.hoverChord
    }
  end
  s.layout, s.origin, s.zoom, s.scorePointer = l,originalOrigin,originalZoom,nil
  renderScale, renderOffsetY = 1,0
  g.dest = dest
  g.blit(10,1,0,0,l.viewport,bufferWidth,page,0,l.viewport,bufferWidth,page)

  local thumbHeight = maximum > 0 and math.max(26,page*page/(maximum+page)) or page
  local thumbTop = l.viewport+(maximum > 0 and scroll/maximum*(page-thumbHeight) or 0)
  s.scoreThumb = {y=thumbTop,h=thumbHeight,page=page,max=maximum}
  rect(l.right+5,l.viewport,8,page,"panel")
  rect(l.right+5,thumbTop,8,thumbHeight,maximum > 0 and "muted" or "border")
  local topRow = s.scoreRows[first]
  local time = topRow and r.TimeMap2_QNToTime(s.project,topRow.start)
  if time then
    local bar = r.format_timestr_pos(time,"",2):match("^[^.]+") or "1"
    label("Bar "..bar,21,l.overview+1,"muted",3,l.left)
  end
  return topRow and topRow.start or s.first, s.scoreRows[last] and s.scoreRows[last].finish or s.last
end

local toolbarTips = {
  transport = "Play or stop REAPER (Space).",
  follow = "Keep the playhead in view during playback.",
  grid = "Set a local snap grid or follow the REAPER arrange grid.",
  length = "Set the duration of new notes or the selected note.",
  tuning = "Choose the guitar tuning for this take.",
  midi = "Set the MIDI channel and velocity for new notes.",
  minus = "Zoom out to see more bars.",
  plus = "Zoom in to see more detail.",
  fit = "Fit the selected MIDI item to the view.",
  position = "Choose a string position for the selected note or chord.",
  fingering = "Set fingering limits or switch to a left-handed view.",
  theme = "Choose a theme or change the accent hue.",
  spelling = "Choose automatic, sharp, or flat note names.",
  notation = "Show the score or switch to the duration-bar tab.",
  scoreScale = "Redraw the staff, tab, and chord diagrams at the selected size.",
  create = "Create a MIDI item on the selected REAPER track."
}

local function drawToolbar(header)
  local function add(id, name, active, run)
    local slot = header.slots[id]
    button(name,slot.x,slot.y,slot.w,active,run,toolbarTips[id])
  end
  if s.take then
    add("transport",r.GetPlayStateEx(s.project) & 1 ~= 0 and "Stop" or "Play",false,transport)
    add("follow","Follow",s.follow,function() s.follow=not s.follow end)
  else
    add("create","New MIDI item",false,createItem)
  end
  add("notation","Notation",s.notation,function()
    s.notation = not s.notation
    if s.take then
      if s.notation then s.scoreReveal = s.playQN or s.cursor
      else setOrigin(s.cursor) end
    end
    r.SetExtState(themeSection,"Notation",s.notation and "1" or "0",true)
  end)
  add("scoreScale","Scale "..s.scoreScale.."%",s.scoreScale ~= 100,chooseScoreScale)
  if s.take then
    add("minus","-",false,function() zoom(s.zoom/1.35,s.origin) end)
    add("plus","+",false,function() zoom(s.zoom*1.35,s.origin) end)
    add("fit","Fit",false,useFit)
    add("grid",s.followArrangeGrid and "Arrange" or "Grid "..steps[s.grid][1],s.followArrangeGrid,chooseGrid)
    add("length","Length "..lengths[s.length][1],false,chooseLength)
    add("midi","MIDI",false,editDefaults)
    add("tuning","Tuning",false,chooseTuning)
  end
  add("fingering","Fingering",s.leftHanded or s.noOpenStrings or s.maxFretSpan ~= nil,chooseFingering)
  if s.take then
    add("position","Position",selected() ~= nil,function()
      local note = selected()
      if note then choosePosition(note) else message("Select a chord box or a note to choose a position.") end
    end)
  end
  add("spelling","#/b",s.spelling ~= "Auto",chooseSpelling)
  add("theme","Theme",false,chooseTheme)
  if s.take then
    local takeName = s.takeName ~= "" and s.takeName or "Untitled MIDI take"
    label(takeName,header.takeX,header.takeY,"muted",1,g.w-20)
  end
end

local function draw()
  if s.take then updateArrangeGrid() end
  local l = s.layout
  local header = s.take and l.header or toolbarLayout(g.w,false)
  s.buttons, s.hits = {}, {}
  rect(0,0,g.w,g.h,"background")
  rect(0,0,g.w,header.bottom,"panel")
  line(0,header.bottom-1,g.w,header.bottom-1,"border")
  drawToolbar(header)
  if g.w < 410 or g.h < minHeight(header) then
    label("Enlarge the window to use the editor.",20,header.bottom+20,"muted",1,g.w-16)
    return
  end
  if not s.take then
    local y = header.bottom+18
    rect(20,y,g.w-40,100,"panel")
    label("Select a MIDI item in REAPER",36,y+16,"text",2,g.w-32)
    label("Use New MIDI item to start a tab on the selected track.",36,y+53,"muted",1,g.w-32)
    if s.status and r.time_precise() < s.statusUntil then label(s.status,20,g.h-29,"amber",1,g.w-16) end
    return
  end

  local viewEnd = s.origin+l.width/s.zoom
  local editQN = r.TimeMap2_timeToQN(s.project,r.GetCursorPositionEx(s.project))
  s.neckQN = s.playQN or (selected() and s.cursor or editQN)
  s.neckNotes, s.activeChord, s.activeRep, s.soundingName = soundingAt(s.neckQN)
  local visibleStart, visibleEnd = s.origin, viewEnd
  if s.notation then visibleStart, visibleEnd = drawScore(l,editQN)
  else drawSystem(l,viewEnd,editQN) end
  rect(l.left,l.overview,l.width,16,"raised")
  rect(l.left,l.overview,l.width,16,"border",false)
  local span = s.last-s.first
  if span > 0 then
    local offset = (visibleStart-s.first)/span*l.width
    local visible = math.min(l.width-offset,(math.min(visibleEnd,s.last)-visibleStart)/span*l.width)
    rect(l.left+offset,l.overview,visible,16,"tealShade")
    rect(l.left+offset,l.overview,visible,16,"teal",false)
  end
  if not s.notation then label("TIMELINE",20,l.overview+1,"muted",3) end
  drawNeck(l)

  local n = selected()
  local detail = "String " .. s.string .. "  " .. noteName(s.tuning[s.string])
  if n then
    detail = noteName(n.pitch,n.a) .. "  |  Ch " .. (n.channel+1) ..
             string.format("  |  %.3g QN",n.finish-n.start) .. (n.muted and "  |  Muted" or "")
  end
  local status = s.status and r.time_precise() < s.statusUntil and s.status or s.readOnly
  line(20,g.h-40,g.w-20,g.h-40,"border")
  label(status or detail,21,g.h-33,status and "amber" or "text",1,g.w-20)
  label("Click a fret to add   |   Drag notes to move   |   Right-click for root or delete   |   Del deletes selection",21,g.h-16,"muted",3,g.w-20)
end

local arrows = {left=1818584692, right=1919379572, up=30064, down=1685026670}
local function handleKey(code, cap)
  if code == 32 then transport() return end
  if not s.take then return end
  if code == 26 or code == 25 then
    if code == 25 or cap & 8 ~= 0 then r.Undo_DoRedo2(s.project) else r.Undo_DoUndo2(s.project) end
    refresh(true)
    return
  end
  if code >= 48 and code <= 57 and cap & (4|16|32) == 0 then
    local digit = string.char(code)
    s.buffer = #s.buffer >= 2 and digit or s.buffer .. digit
    return
  end
  if code == 13 then enterFret() return end
  if code == 8 and s.buffer ~= "" then s.buffer = s.buffer:sub(1,-2) return end
  if code == 6579564 or code == 127 or code == 8 then removeNote() return end
  if code == 27 then s.noteId, s.buffer, s.neckDrag = nil, "", nil return end
  local dx = code == arrows.left and -1 or (code == arrows.right and 1 or 0)
  local dy = code == arrows.up and -1 or (code == arrows.down and 1 or 0)
  if dx == 0 and dy == 0 then return end
  local n = selected()
  if cap & 8 ~= 0 and n then
    local lane = (n.lane or s.string) + dy
    if lane < 1 or lane > 6 then return end
    local start = advanceGrid(n.start,dx)
    local duration = n.finish-n.start
    if dx ~= 0 and start+duration > s.last+epsilon then
      message("The note would extend beyond the MIDI item.") return
    end
    changeNote(n,lane,n.pitch,start,duration,"Move note")
  else
    selectCell(advanceGrid(s.cursor,dx),clamp(s.string+dy,1,6))
  end
end
local function selectTimelineCell(l, x, lane)
  local qn = qnAt(x)
  if qn >= (l.scoreEnd or s.last) then return end
  selectCell(qn,lane)
  seek(s.cursor)
end

local function handleLaneMouse(l,clicked,rightClicked,cap)
  local x,y = mousePosition()
  if clicked or rightClicked then
    local event = s.hoverChord
    if not event then
      for i = #s.chordHits, 1, -1 do
        local hit = s.chordHits[i]
        if hover(hit.x,hit.y,hit.w,hit.h) then event = hit.event break end
      end
    end
    if event then
      local note = event.chord.note
      s.noteId, s.repeatNumber = note.id, event.rep
      s.cursor, s.string, s.buffer = event.qn, note.lane or s.string, ""
      if rightClicked then choosePosition(note) else seek(event.qn) end
      return
    end
  end
  if cap & 1 == 0 then s.drag = nil end
  if not s.notation and clicked and hover(l.left,l.overview,l.width,16) then s.drag = true end
  if not s.notation and s.drag then
    setOrigin(s.first+clamp((x-l.left)/l.width,0,1)*(s.last-s.first)-l.width/s.zoom/2)
  elseif clicked and hover(l.left,l.ruler,l.width,36) then
    selectTimelineCell(l,x,s.string)
  elseif s.notation and (clicked or rightClicked) and hover(l.left,l.notation,l.width,l.top-l.notation) then
    local nearest, distance = nil, 100
    for _, hit in ipairs(s.staffHits) do
      local dx, dy = x-hit.x,y-hit.y
      local squared = dx*dx+dy*dy
      if squared < distance then nearest, distance = hit, squared end
    end
    if nearest and s.byId[nearest.n.id] then
      local note = nearest.n
      s.noteId, s.cursor, s.string = note.id, nearest.qn, note.lane or s.string
      s.repeatNumber, s.buffer = nearest.rep, ""
      if rightClicked then choosePosition(note) end
    elseif clicked then
      selectTimelineCell(l,x,s.string)
    end
  elseif (clicked or rightClicked) and hover(l.left,l.top,l.width,l.extra-l.top) then
    for i = #s.hits, 1, -1 do
      local hit = s.hits[i]
      if hover(hit.x,hit.y,hit.w,hit.h) then
        if not s.byId[hit.n.id] then message("Resolve duplicate notes in REAPER's MIDI editor.") return end
        s.noteId, s.cursor = hit.n.id, clamp(hit.qn,s.first,s.last)
        s.repeatNumber, s.string, s.buffer = hit.rep, hit.n.lane or s.string, ""
        if rightClicked then choosePosition(hit.n) end
        return
      end
    end
    if clicked and y < l.tabEnd then
      selectTimelineCell(l,x,1+math.floor((y-l.top)/l.row))
    end
  end

  if g.mouse_wheel ~= 0 then
    local amount = g.mouse_wheel / 120
    if cap & 4 ~= 0 then
      zoom(s.zoom*(1.2^amount),clamp(qnAt(x),s.origin,s.origin+l.width/s.zoom))
    else
      setOrigin(s.origin-amount*l.width/s.zoom*0.15)
    end
  end
  if g.mouse_hwheel ~= 0 then setOrigin(s.origin+g.mouse_hwheel/120*l.width/s.zoom*0.15) end
end

local function handleScoreMouse(l, clicked, rightClicked, cap)
  local x,y = g.mouse_x,g.mouse_y
  if cap & 1 == 0 then s.scoreDrag = nil end
  local thumb = s.scoreThumb
  if clicked and hover(l.right+4,l.viewport,14,thumb.page) and thumb.max > 0 then
    s.scoreDrag = y >= thumb.y and y < thumb.y+thumb.h and y-thumb.y or thumb.h/2
  end
  if s.scoreDrag then
    s.scoreScroll = clampScoreScroll(l,(y-l.viewport-s.scoreDrag)*thumb.max/(thumb.page-thumb.h))
    return
  end
  if clicked and hover(l.left,l.overview,l.width,16) then
    local fraction = clamp((x-l.left)/l.width,0,1)
    local qn = math.min(s.last-epsilon,s.first+fraction*(s.last-s.first))
    local index = rowAt(s.scoreRows,qn)
    if index then s.scoreScroll = clampScoreScroll(l,(index-1)*l.systemHeight*l.scale) end
    return
  end
  if not hover(20,l.viewport,g.w-24,thumb.page) then return end

  local point = scorePointer(l)
  for _, visible in ipairs(s.scoreVisible) do
    local row = visible.layout
    if point.y >= row.ruler and point.y < row.ruler+l.systemHeight then
      local qn = visible.row.start+(point.x-row.left)/visible.zoom
      if g.mouse_wheel ~= 0 then
        local amount = g.mouse_wheel/120
        if cap & 4 ~= 0 then
          s.zoom = clamp(s.zoom*1.2^amount,8,512)
          s.scoreReveal = clamp(qn,visible.row.start,visible.row.finish-epsilon)
        else
          s.scoreScroll = clampScoreScroll(l,(s.scoreScroll or 0)-amount*92)
        end
        return
      end
      if clicked or rightClicked then
        local origin, zoomLevel = s.origin,s.zoom
        s.layout, s.origin, s.zoom, s.scorePointer = row,visible.row.start,visible.zoom,point
        s.hits, s.staffHits = visible.hits,visible.staffHits
        s.chordHits, s.hoverChord = visible.chordHits,visible.hoverChord
        handleLaneMouse(row,clicked,rightClicked,cap)
        s.layout, s.origin, s.zoom, s.scorePointer = l,origin,zoomLevel,nil
      end
      return
    end
  end
  if g.mouse_wheel ~= 0 and cap & 4 == 0 then
    s.scoreScroll = clampScoreScroll(l,(s.scoreScroll or 0)-g.mouse_wheel/120*92)
  end
end

local function neckNoteMenu(note)
  local chord = s.activeChord
  local actions = {"Delete note"}
  if chord then
    actions[2] = "Set "..pitchClassName(note.pitch%12,chord.a).." as chord root"
    if s.chordRoots[chord.a] ~= nil then actions[3] = "Use automatic chord root" end
  end
  local choice = menu(actions)
  if choice == 1 then
    removeNote()
  elseif (choice == 2 or choice == 3) and ready() then
    local root = choice == 2 and note.pitch%12 or nil
    if s.chordRoots[chord.a] == root then return end
    local map = {}
    for ppq, pc in pairs(s.chordRoots) do map[ppq] = pc end
    map[chord.a] = root
    edit(choice == 2 and "Set chord root" or "Use automatic chord root",function()
      return r.GetSetMediaItemTakeInfo_String(s.take,rootsKey,encodeMap(map),true)
    end)
  end
end

local function handleNeckMouse(l, clicked, rightClicked, cap)
  local lane,fret = neckCell(l)
  local drag = s.neckDrag
  if drag then
    if cap & 1 == 0 then
      s.neckDrag = nil
      local note = s.byId[drag.id]
      if lane and note and note.lane == drag.lane and (lane ~= drag.lane or fret ~= drag.fret) then
        changeNote(note,lane,s.tuning[lane]+fret,nil,nil,"Move fretboard note")
      end
    end
    return true
  end
  if not lane or not (clicked or rightClicked) then return false end
  for _, dot in ipairs(s.neckNotes) do
    if dot.lane == lane and dot.fret == fret then
      local note = s.byId[dot.id]
      if not note then
        message("Resolve duplicate notes in REAPER's MIDI editor.")
        return true
      end
      s.noteId, s.string, s.buffer, s.repeatNumber = note.id, lane, "", s.activeRep or 0
      if not s.playQN then s.cursor = s.neckQN end
      if rightClicked then neckNoteMenu(note)
      elseif not s.readOnly then s.neckDrag = dot end
      return true
    end
  end
  if clicked then
    changeNote(nil,lane,s.tuning[lane]+fret,s.cursor,lengths[s.length][2],"Insert note")
  end
  return true
end

local function handleMouse()
  local l = s.layout
  local cap = g.mouse_cap
  local clicked = cap & 1 ~= 0 and s.mouse & 1 == 0
  local rightClicked = cap & 2 ~= 0 and s.mouse & 2 == 0
  if clicked then
    for _, b in ipairs(s.buttons) do
      if hover(b.x,b.y,b.w,b.h) then b.run() return end
    end
  end
  if not s.take or g.w < 410 or g.h < minHeight(l.header) then return end
  if handleNeckMouse(l,clicked,rightClicked,cap) then return end
  if s.notation then return handleScoreMouse(l,clicked,rightClicked,cap) end
  handleLaneMouse(l,clicked,rightClicked,cap)
end


local function frame()
  local code = g.getchar()
  if code < 0 then return end
  updatePalette()
  s.layout = layout()
  refresh(false)
  if s.take then
    setOrigin(s.origin)
    local state = r.GetPlayStateEx(s.project)
    s.playQN = state & 1 ~= 0 and r.TimeMap2_timeToQN(s.project,r.GetPlayPosition2Ex(s.project)) or nil
    if not s.notation and s.follow and s.playQN and not s.drag and s.playQN >= s.first and s.playQN < s.last then
      reveal(s.playQN)
    end
  end
  draw()
  drawTooltip(r.time_precise())
  handleMouse()
  if code ~= 0 then handleKey(code,g.mouse_cap) end
  s.mouse = g.mouse_cap
  g.mouse_wheel, g.mouse_hwheel = 0, 0
  g.update()
  r.defer(frame)
end

g.init(title,1120,760,0)
loadFonts(1,0)
r.atexit(function() g.quit() end)
frame()
