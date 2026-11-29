local choir = {}
local warningSeconds = 1.75

local function lyricKey(text)
  -- Chart authors sometimes vary case, spacing and punctuation between refrains.
  return (text or ""):lower():gsub("[%s%p]+", "")
end

local function hasGoldenNote(notes)
  for _, note in ipairs(notes or {}) do
    if note.NoteType == 2 or note.NoteType == 4 then return true end
  end
  return false
end

function choir.plan(lines, random)
  local eligible, repeatCounts = {}, {}
  for _, line in ipairs(lines or {}) do
    if line.Scored and type(line.StartSeconds) == "number" and
       type(line.EndSeconds) == "number" and line.EndSeconds > line.StartSeconds then
      local key = lyricKey(line.Lyric)
      repeatCounts[key] = (repeatCounts[key] or 0) + 1
      eligible[#eligible + 1] = {
        first = line.StartSeconds, last = line.EndSeconds, key = key,
        golden = hasGoldenNote(line.Notes), occurrence = repeatCounts[key],
      }
    end
  end
  if #eligible == 0 then return {} end
  local count = math.max(1, math.floor(#eligible * (0.05 + random() * 0.05) + 0.5))
  for index, line in ipairs(eligible) do
    local repeated = line.key ~= "" and repeatCounts[line.key] > 1
    line.priority = repeated and (line.occurrence > 1 and 3 or 2) or (line.golden and 1 or 0)
    line.pick = random()
    line.index = index
  end
  table.sort(eligible, function(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    if a.pick ~= b.pick then return a.pick < b.pick end
    return a.index < b.index
  end)

  local selected = {}
  for _, line in ipairs(eligible) do
    local warning = line.first - warningSeconds
    local overlaps = false
    for _, other in ipairs(selected) do
      if warning < other.last and line.last > other.warning then overlaps = true; break end
    end
    if not overlaps then
      selected[#selected + 1] = {warning = warning, first = line.first, last = line.last}
      if #selected == count then break end
    end
  end
  table.sort(selected, function(a, b) return a.warning < b.warning end)
  return selected
end

function choir.clear(state, emit)
  if state.phase then emit(nil) end
  state.phase = nil
end

function choir.update(state, time, playback, emit)
  if state.playback ~= playback then
    choir.clear(state, emit)
    state.playback = playback
  end
  local low, high = 1, #state.timeline
  while low <= high do
    local middle = math.floor((low + high) / 2)
    if state.timeline[middle].warning <= time then low = middle + 1 else high = middle - 1 end
  end
  local cue = state.timeline[high]
  local phase
  if cue and time < cue.last then phase = time >= cue.first and "sing" or "ready" end
  if phase ~= state.phase then
    state.phase = phase
    emit(phase)
  end
end

return choir
