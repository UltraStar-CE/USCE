local LineEffects = {}

LineEffects.kinds = {
  {option = "hide_lyrics", effect = "hideLyrics", intro = "PARTY_LINE_LYRICS"},
  {option = "hide_notes", effect = "hideNotes", intro = "PARTY_LINE_NOTES"},
  {option = "mute_music", effect = "muteMusic", intro = "PARTY_LINE_MUSIC"},
  {option = "mute_vocals", effect = "muteVocals", intro = "PARTY_LINE_VOCALS"},
}

function LineEffects.choose()
  local names, enabled = {}, {}
  if type(ScreenSing.GetPerformancePosition) == "function" and type(ScreenSing.SetPerformanceEffects) == "function" then
    for _, kind in ipairs(LineEffects.kinds) do
      local chance = Party.GetOption(kind.option) or 0
      if chance == 100 or (chance > 0 and math.random() * 100 < chance) then
        enabled[#enabled + 1] = {effect = kind.effect, chance = chance}
        names[#names + 1] = Usdx.Translate(kind.intro)
      end
    end
  end
  if #enabled > 0 then return {enabled = enabled, applied = 0}, names end
  return nil, names
end

function LineEffects.prepare(challenges, song, chart)
  local eligible = {}
  local hiddenLyrics = {}
  for index, line in ipairs(chart) do
    if line.Scored and line.End > line.Start then
      eligible[#eligible + 1] = {index = index, first = line.Start, last = line.End}
    end
  end

  local changes, beats = {}, {}
  local function ChangeAt(beat, effect, delta)
    if not changes[beat] then
      changes[beat] = {}
      beats[#beats + 1] = beat
    end
    changes[beat][effect] = (changes[beat][effect] or 0) + delta
  end

  local function SelectLines(index, challenge)
    local exactCount = #eligible * challenge.chance / 1000
    local count = math.floor(exactCount)
    if exactCount > count and math.random() < exactCount - count then count = count + 1 end

    -- Sample without replacement, without copying the whole chart per effect.
    local swapped = {}
    for first = 1, count do
      local chosen = first + math.floor(math.random() * (#eligible - first + 1))
      local line = eligible[swapped[chosen] or chosen]
      swapped[chosen] = swapped[first] or first
      ChangeAt(line.first, index, 1)
      ChangeAt(line.last, index, -1)
      if challenge.effect == "hideLyrics" then hiddenLyrics[#hiddenLyrics + 1] = line.index end
    end
  end

  local vocals
  for index, challenge in ipairs(challenges.enabled) do
    if challenge.effect == "muteVocals" then vocals = index else SelectLines(index, challenge) end
  end

  local function FinishTimeline()
    -- The preview may still be open at SongLoaded. The singing stream and its
    -- instrumental are ready by the first CheckRandomTarget call.
    if vocals and type(ScreenSing.HasInstrumentalTrack) == "function" and
       ScreenSing.HasInstrumentalTrack() then
      SelectLines(vocals, challenges.enabled[vocals])
    end
    table.sort(beats)
    local timeline, active = {}, {}
    for _, beat in ipairs(beats) do
      for index, delta in pairs(changes[beat]) do active[index] = (active[index] or 0) + delta end
      local mask, effects = 0, {}
      for index, challenge in ipairs(challenges.enabled) do
        if (active[index] or 0) > 0 then
          mask = mask + 2 ^ (index - 1)
          effects[challenge.effect] = true
        end
      end
      timeline[#timeline + 1] = {beat = beat, mask = mask, effects = effects}
    end
    challenges.timeline, challenges.finishTimeline = timeline, nil
  end
  challenges.song, challenges.finishTimeline = song, FinishTimeline
  if #hiddenLyrics > 0 and type(ScreenSing.SetHiddenLyricLines) == "function" then
    ScreenSing.SetHiddenLyricLines(hiddenLyrics)
  end
end

local function SetChallengeState(challenges, state)
  local mask = state and state.mask or 0
  if mask == challenges.applied then return end
  ScreenSing.SetPerformanceEffects(mask ~= 0 and state.effects or nil)
  challenges.applied = mask
end

function LineEffects.update(challenges)
  local beat, playback, song = ScreenSing.GetPerformancePosition()
  if beat == nil or song == nil then return end
  if challenges.song ~= song then LineEffects.prepare(challenges, song, ScreenSing.GetSongLines() or {}) end
  if challenges.finishTimeline then challenges.finishTimeline() end
  if challenges.playback ~= playback then
    -- The host has already restored settings on the previous playback pass.
    challenges.playback, challenges.applied = playback, 0
  end
  local timeline = challenges.timeline
  local low, high = 1, #timeline
  while low <= high do
    local middle = math.floor((low + high) / 2)
    if timeline[middle].beat <= beat then low = middle + 1 else high = middle - 1 end
  end
  SetChallengeState(challenges, timeline[high])
end

function LineEffects.clear(challenges)
  SetChallengeState(challenges, nil)
end

return LineEffects
