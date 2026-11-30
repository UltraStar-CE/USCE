-- Run from the repository root with Lua.
local modes, optionValues = {}, {}
local scores, places, stops, complete, voided
function register() end
function require() end
Party = {
  Register = function(definition) modes[definition.Name] = definition end,
  GetOption = function(key) return optionValues[key] end,
  GetTeams = function() return {{Name = "Blue"}, {Name = "Gold"}, {Name = "Green"}} end,
  SetRoundRanking = function(result) places = result end,
  VoidRound = function() voided = true end,
}
ScreenSing = {
  GetPerformanceComplete = function() return complete end,
  GetScores = function() return scores end,
  SetScoreRows = function(rows)
    assert(rows[1].label == "Blue" and rows[2].members[1] == 2)
    for i, row in ipairs(rows) do assert(row.value == scores[i]) end
  end,
  Finish = function() stops = stops + 1 end,
}
Usdx = {
  LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end,
  Translate = function(key)
    if key == "PARTY_RACE_FULL_INTRO" then return "Sing the full song" end
    if key == "PARTY_OPTION_FULL" then return "Full song" end
    if key == "PARTY_RACE_SHORT_GOAL" then return "First to {target}" end
    if key == "PARTY_RACE_CHALLENGES_INTRO" then return "{goal} - may drop out: {challenges}" end
    if key:match("^PARTY_LINE_") then return key:sub(12):lower() end
    assert(key == "PARTY_RACE_TARGET_INTRO")
    return "First to {target} wins"
  end,
}
dofile("game/plugins/team-score-race.usdx")
assert(plugin_init())
local mode = modes.Until5000Team
assert(mode.Options[1].default == 5000)

local function start(goal)
  optionValues, stops, places, complete, voided = {target = goal}, 0, nil, false, false
  _G[mode.BeforeSing]()
end

start(3000)
scores = {100, 2999, 1200}
_G[mode.OnSing]()
assert(stops == 0)
scores = {3100, 3050, 1300}
_G[mode.OnSing]()
scores = {3200, 3050, 4000}
_G[mode.OnSing]()
_G[mode.AfterSing]()
assert(stops == 1 and table.concat(places, ",") == "1,1,2")

start(5000)
scores = {1200, 3200, 1200}
_G[mode.OnSing]()
complete = true
_G[mode.AfterSing]()
assert(stops == 0 and table.concat(places, ",") == "2,1,2")

start(9000)
scores = {100, 0, 0}
_G[mode.OnSing]()
_G[mode.AfterSing]()
assert(voided and places == nil and stops == 0)

mode = modes.RandomTargetTeam
assert(mode.Options[1].default == 0 and mode.Options[1].maximum == mode.Options[2].key)
assert(mode.Options[2].default == 10000 and mode.Options[2].labels[10000] == "PARTY_OPTION_FULL")

local originalRandom = math.random
local randomRoll, draws
math.random = function()
  draws = draws + 1
  return randomRoll
end
local function prepare(minimum, maximum, roll)
  optionValues, stops, places, complete, voided = {min_target = minimum, max_target = maximum}, 0, nil, false, false
  randomRoll, draws = roll, 0
  return _G[mode.PrepareRound]()
end

assert(prepare(0, 10000, 0.49) == "Sing the full song")
assert(prepare(0, 10000, 0.50) == "First to 1000 wins")
assert(prepare(0, 10000, 0.99) == "First to 9000 wins")
-- Sample bin midpoints to verify the Full chance and uniform shorter targets.
local function checkDistribution(minimum, bins, fullCount)
  local counts = {}
  for i = 0, bins - 1 do
    local intro = prepare(minimum, 10000, (i + 0.5) / bins)
    counts[intro] = (counts[intro] or 0) + 1
  end
  assert(counts["Sing the full song"] == fullCount)
  for goal = math.max(1000, minimum), 9000, 1000 do
    assert(counts["First to " .. goal .. " wins"] == 10)
  end
end
checkDistribution(0, 180, 90)
checkDistribution(5000, 200, 150)
assert(prepare(4000, 10000, 0.69) == "Sing the full song")
assert(prepare(4000, 10000, 0.71) == "First to 4000 wins")
assert(prepare(4000, 10000, 0.99) == "First to 9000 wins")
assert(prepare(2000, 4000, 0.01) == "First to 2000 wins")
assert(prepare(2000, 4000, 0.45) == "First to 3000 wins")
assert(prepare(2000, 4000, 0.99) == "First to 4000 wins")
assert(prepare(7000, 7000, 0.45) == "First to 7000 wins" and draws == 0)

assert(prepare(2000, 4000, 0.45) == "First to 3000 wins" and draws == 1)
_G[mode.BeforeSing]()
scores = {2800, 2900, 100}
_G[mode.OnSing]()
assert(stops == 0)
_G[mode.BeforeSing]()
randomRoll = 0.99
scores = {3010, 3030, 230}
_G[mode.OnSing]()
_G[mode.AfterSing]()
assert(draws == 1 and stops == 1 and table.concat(places, ",") == "1,1,2")

assert(prepare(10000, 10000, 0.99) == "Sing the full song" and draws == 0)
_G[mode.BeforeSing]()
scores = {10000, 10000, 5000}
_G[mode.OnSing]()
assert(stops == 0)
complete = true
_G[mode.AfterSing]()
assert(not voided and table.concat(places, ",") == "1,1,2")

assert(prepare(0, 10000, 0.49) == "Sing the full song" and draws == 1)
_G[mode.BeforeSing]()
scores = {10000, 9000, 5000}
_G[mode.OnSing]()
_G[mode.AfterSing]()
assert(stops == 0 and voided and places == nil)

local beat, playback, song = 0, 1, 1
local trackAvailable, lineReads, effectChanges, effects = true, 0, 0, nil
local lyricMask, lyricMaskWrites = nil, 0
local chart = {{Start = 0, End = 6, Scored = false}}
for line = 1, 10 do chart[#chart + 1] = {Start = line * 10, End = line * 10 + 8, Scored = true} end
ScreenSing.GetPerformancePosition = function() return beat, playback, song end
ScreenSing.GetSongLines = function()
  lineReads = lineReads + 1
  return chart
end
ScreenSing.SetPerformanceEffects = function(value)
  effectChanges, effects = effectChanges + 1, value
end
ScreenSing.HasInstrumentalTrack = function() return trackAvailable end
ScreenSing.SetHiddenLyricLines = function(indices)
  lyricMask, lyricMaskWrites = indices, lyricMaskWrites + 1
end

local function PrepareChallenges(options, rolls)
  optionValues, stops, places, complete, voided = options, 0, nil, false, false
  optionValues.min_target = options.min_target or 10000
  optionValues.max_target = options.max_target or 10000
  randomRoll, draws = nil, 0
  math.random = function()
    draws = draws + 1
    return assert(rolls[draws], "unexpected draw")
  end
  local instruction = _G[mode.PrepareRound]()
  _G[mode.BeforeSing]()
  scores = {0, 0, 0}
  return instruction
end

local function Tick(atBeat)
  beat = atBeat
  _G[mode.OnSing]()
end

assert(PrepareChallenges({min_target = 3000, max_target = 3000, hide_notes = 100}, {}) ==
  "First to 3000 - may drop out: notes")

local function AssertEffect(key)
  assert(effects and effects[key] and next(effects, key) == nil and next(effects) == key)
end

assert(PrepareChallenges({hide_lyrics = 100, hide_notes = 100, mute_music = 100, mute_vocals = 100},
  {0.11, 0.22, 0.33, 0.44}) == "Full song - may drop out: lyrics, notes, music, vocals")
assert(draws == 0 and lineReads == 0)
assert(mode.SongLoaded and not modes.Until5000Team.SongLoaded)
trackAvailable = false -- the song-selection preview did not open the instrumental
_G[mode.SongLoaded]()
-- The second selected scored line is chart index 3 because of the leading unscored entry.
assert(lyricMaskWrites == 1 and #lyricMask == 1 and lyricMask[1] == 3 and effects == nil and draws == 3)
trackAvailable = true -- singing playback has now opened both streams
Tick(0)
assert(draws == 4 and lineReads == 1 and effects == nil)
Tick(20)
AssertEffect("hideLyrics")
Tick(24)
assert(effectChanges == 1)
Tick(28)
assert(effectChanges == 2 and effects == nil)
Tick(30)
AssertEffect("hideNotes")
Tick(40)
AssertEffect("muteMusic")
Tick(50)
AssertEffect("muteVocals")

-- The host clears effects when playback seeks or restarts, including within the same line.
playback, effects = playback + 1, nil
Tick(51)
AssertEffect("muteVocals")
_G[mode.BeforeSing]()
playback, effects = playback + 1, nil
Tick(20)
AssertEffect("hideLyrics")
assert(draws == 4 and lineReads == 1 and lyricMaskWrites == 1)
_G[mode.AfterSing]()
assert(effects == nil)

-- Two independent rules can coincide; a seek out of that line restores both.
PrepareChallenges({hide_notes = 100, mute_music = 100}, {0.22, 0.22})
Tick(30)
assert(effects and effects.hideNotes and effects.muteMusic)
Tick(0)
assert(effects == nil)
Tick(31)
assert(effects and effects.hideNotes and effects.muteMusic and draws == 2)
_G[mode.AfterSing]()
assert(effects == nil)

-- Missing instrumental skips selection entirely, while a zero option never activated.
trackAvailable = false
assert(PrepareChallenges({mute_vocals = 100}, {}) == "Full song - may drop out: vocals")
Tick(10)
assert(draws == 0 and effects == nil)
_G[mode.AfterSing]()

chart = {{Start = 10, End = 20, Scored = true}}
assert(PrepareChallenges({hide_lyrics = 50}, {0.49, 0.04, 0}) ==
  "Full song - may drop out: lyrics")
Tick(10)
AssertEffect("hideLyrics")
assert(draws == 3)
_G[mode.AfterSing]()
assert(PrepareChallenges({hide_lyrics = 50}, {0.51}) == "Sing the full song")
Tick(10)
assert(draws == 1 and effects == nil)
_G[mode.AfterSing]()
assert(PrepareChallenges({hide_lyrics = 50}, {0.49, 0.06}) ==
  "Full song - may drop out: lyrics")
Tick(10)
assert(draws == 2 and effects == nil)
_G[mode.AfterSing]()

mode = modes.Until5000Team
local priorReads = lineReads
start(9000)
optionValues.hide_lyrics = 100
scores = {10, 10, 10}
Tick(10)
assert(effects == nil and lineReads == priorReads)
_G[mode.AfterSing]()

math.random = originalRandom
