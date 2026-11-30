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

local function hasPitchOpportunity(line)
  for _, note in ipairs(line.Notes or {}) do
    if (note.NoteType == 1 or note.NoteType == 2) and type(note.Tone) == "number" and
       note.StartSeconds and note.EndSeconds and
       math.min(line.EndSeconds, note.EndSeconds) - math.max(line.StartSeconds, note.StartSeconds) >= 0.1 then
      return true
    end
  end
  return false
end

function choir.plan(lines, random, shared, pitched)
  local eligible, repeatCounts = {}, {}
  for chartIndex, line in ipairs(lines or {}) do
    if line.Scored and (not shared or lyricKey(line.Lyric) ~= "") and type(line.StartSeconds) == "number" and
       type(line.EndSeconds) == "number" and line.EndSeconds > line.StartSeconds and
       (not pitched or hasPitchOpportunity(line)) then
      local key = lyricKey(line.Lyric)
      repeatCounts[key] = (repeatCounts[key] or 0) + 1
      eligible[#eligible + 1] = {
        first = line.StartSeconds, last = line.EndSeconds, key = key,
        golden = hasGoldenNote(line.Notes), occurrence = repeatCounts[key], chartIndex = chartIndex,
      }
    end
  end
  if #eligible == 0 then return {} end
  local count = math.max(1, math.floor(#eligible * (0.05 + random() * 0.05) + 0.5))
  for index, line in ipairs(eligible) do
    local repeated = line.key ~= "" and repeatCounts[line.key] > 1
    line.priority = repeated and (line.occurrence > 1 and not shared and 3 or 2) or (line.golden and 1 or 0)
    line.pick = random()
    line.index = index
  end
  table.sort(eligible, function(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    if a.pick ~= b.pick then return a.pick < b.pick end
    return a.index < b.index
  end)

  if shared and eligible[1].priority > 0 then count = #eligible end
  local selected = {}
  for _, line in ipairs(eligible) do
    if shared and line.priority < eligible[1].priority then break end
    local warning = line.first - warningSeconds
    local overlaps = false
    for _, other in ipairs(selected) do
      if warning < other.last and line.last > other.warning then overlaps = true; break end
    end
    if not overlaps then
      selected[#selected + 1] = {warning = warning, first = line.first, last = line.last,
        chartIndex = line.chartIndex}
      if #selected == count then break end
    end
  end
  table.sort(selected, function(a, b) return a.warning < b.warning end)
  return selected
end

function choir.settleShared(plan, groups, event)
  if event.track ~= 1 or event.line <= (plan.lastLine or 0) then return end
  local facts = {}
  for _, singer in ipairs(event.singers) do facts[singer.player] = singer.exactScore or singer.score end
  local shared = plan.selected[event.line]
  local scores = {}
  for team, group in ipairs(groups) do
    local count = shared and #group.members or 1
    local total = 0
    for index = 1, count do
      local points = facts[group.members[index]]
      if points == nil then return end
      total = total + points
    end
    scores[team] = total / count
  end
  plan.lastLine = event.line
  for team, points in ipairs(scores) do plan.points[team] = (plan.points[team] or 0) + points end
end

function choir.pitchSamples(lines, timeline)
  local samples = {}
  local interval, margin = 0.25, 0.05
  for _, cue in ipairs(timeline) do
    local line = lines[cue.chartIndex]
    local secondsPerBeat = (cue.last - cue.first) / (line.End - line.Start)
    for _, note in ipairs(line.Notes or {}) do
      if (note.NoteType == 1 or note.NoteType == 2) and type(note.Tone) == "number" then
        local first = note.StartSeconds or (cue.first + (note.Start - line.Start) * secondsPerBeat)
        local last = math.min(cue.last, note.EndSeconds or (first + note.Length * secondsPerBeat))
        first = math.max(cue.first, first)
        if last - first >= margin * 2 then
          local count = math.max(1, math.floor((last - first) / interval))
          for index = 1, count do
            samples[#samples + 1] = {time = first + (index - 0.5) * (last - first) / count,
              tone = note.Tone, warning = cue.warning, first = cue.first}
          end
        end
      end
    end
  end
  table.sort(samples, function(a, b) return a.time < b.time end)
  return samples
end

-- Identities are a frozen, host-validated roster. Every planned sample counts
-- in the denominator, including silence, missing input and later disconnects.
function choir.newBonus(roster, teamCount, sampleCount, cap, onlyTeam)
  local state = {teamById = {}, counts = {}, hits = {}, next = 1, samples = sampleCount, cap = cap}
  for team = onlyTeam or 1, onlyTeam or teamCount do state.counts[team], state.hits[team] = 0, 0 end
  for _, phone in ipairs(roster) do
    local team = phone.team
    if state.counts[team] and not state.teamById[phone.id] then
      state.teamById[phone.id] = team
      state.counts[team] = state.counts[team] + 1
    end
  end
  for _, count in pairs(state.counts) do
    if count == 0 then return nil end
  end
  return state
end

-- The caller supplies only host-measured hits. Several phones may report the
-- same sample, but it is settled once and each frozen owner votes once.
function choir.settle(state, sample, hits)
  if sample ~= state.next or sample > state.samples then return false end
  state.next = state.next + 1
  for id, hit in pairs(hits) do
    local team = state.teamById[id]
    if team and hit == true then state.hits[team] = state.hits[team] + 1 end
  end
  return true
end

function choir.points(state, team)
  if not state or not state.counts[team] or state.counts[team] == 0 or state.samples == 0 then return 0 end
  return math.floor(state.cap * state.hits[team] / (state.counts[team] * state.samples))
end

local function readFloor(plan, sample, time, read)
  if plan.floorFor == sample.first or time < sample.first + 0.04 then return end
  plan.floorFor, plan.floors = sample.first, {}
  for _, phone in ipairs(plan.phones) do
    plan.floors[phone.id] = read(phone.id, phone.slot, sample.first - 0.24)
  end
end

function choir.observe(plan, time, playback, read)
  local state = plan.bonus
  if not state or plan.invalid or not plan.samples then return end
  if plan.capturePlayback ~= nil and plan.capturePlayback ~= playback then
    plan.invalid = true
    plan.bonus = nil
    return
  end
  plan.capturePlayback = playback
  local sample = plan.samples[state.next]
  if sample then readFloor(plan, sample, time, read) end
  -- Allow the synchronized capture to arrive, while it remains in history.
  while sample and sample.time <= time - 0.28 do
    local hits = {}
    if time - sample.time < 0.85 then
      readFloor(plan, sample, time, read)
      for _, phone in ipairs(plan.phones) do
        local floor = plan.floors and plan.floors[phone.id]
        if floor ~= nil then
          local rms, pitch = read(phone.id, phone.slot, sample.time)
          if rms and pitch == sample.tone % 12 and rms >= math.max(96, floor * 2.5) then
            hits[phone.id] = true
          end
        end
      end
    end
    choir.settle(state, state.next, hits)
    sample = plan.samples[state.next]
  end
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
