-- Run from the repository root with Lua.
local modes, options, voices, scores, settings, shown, ranking, stops, refusal
local available, groupsAvailable, complete
function register() end
function require() end
Usdx = {
  Translate = function(key)
    if key == "PARTY_RACE_SHORT_GOAL" then return "{target} points" end
    return key
  end,
  LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end,
}
Party = {
  GetMaxTeamVoices = function() return 8 end,
  Register = function(mode) modes[mode.Name] = mode end,
  GetOption = function(key) return options[key] end,
  GetTeams = function() return {{Name = "Blue"}, {Name = "Gold"}} end,
  SetTeamVoices = function(requested) voices = requested; return available end,
  GetSingerGroups = function()
    if not groupsAvailable then return nil end
    if voices == 3 then return {{members = {1, 3, 5}}, {members = {2, 4, 6}}} end
    if voices == 2 then return {{members = {1, 3}}, {members = {2, 4}}} end
    return {{members = {1}}, {members = {2}}}
  end,
  SetRoundUnavailable = function(reason) refusal = reason end,
  SetLineCheckpointEnabled = function() end,
  SetRoundRanking = function(places) ranking = places end,
  VoidRound = function() refusal = "void" end,
}
ScreenSing = {
  GetScores = function() return scores end,
  SetScoreRows = function(rows) shown = rows end,
  SetSettings = function(newSettings) settings = newSettings end,
  GetPerformanceComplete = function() return complete end,
  Finish = function() stops = stops + 1 end,
}

modes = {}
dofile("game/plugins/team-score-race.usdx")
assert(plugin_init() and modes.TeamHandicap)
local mode = modes.RandomTargetTeam
local prepare, start, tick, line, finish = _G[mode.PrepareRound], _G[mode.BeforeSing],
  _G[mode.OnSing], _G[mode.OnLine], _G[mode.AfterSing]

local function selectRound(duet, handicap, cues)
  options = {min_target = 5000, max_target = 5000, team_voices = duet + 1, handicap = handicap, cues = cues}
  scores, settings, shown, ranking, stops, refusal = {}, nil, nil, nil, 0, nil
  available, groupsAvailable, complete = true, true, false
end

local function checkRank(first, second)
  finish()
  assert(ranking[1] == first and ranking[2] == second)
end

for _, cues in ipairs({0, 1, 3}) do
  selectRound(1, 0, cues)
  assert(prepare():find("5000", 1, true) and voices == 2)
  start()
  if cues == 0 then
    assert(settings == nil)
  else
    assert(settings.LyricsVisible == false)
    if cues == 3 then assert(#settings.NotesVisible == 0) end
    settings = nil
    start() -- Native R resets settings, then reapplies round rules.
    assert(settings.LyricsVisible == false)
  end
  scores = {6000, 4700, 3500, 5700}
  tick()
  assert(stops == 1 and shown[1].value == 4750 and shown[2].value == 5200)
  assert(table.concat(shown[1].members, ",") == "1,3")
  assert(table.concat(shown[2].members, ",") == "2,4")
  checkRank(2, 1)
end

local selector
for _, option in ipairs(mode.Options) do
  if option.key == "team_voices" then selector = option end
end
assert(selector.default == 1 and table.concat(selector.values, ",") == "1,2,3,4,5,6,7,8")
selectRound(0, 0, 1)
options.team_voices = 3
prepare()
assert(voices == 3)
start()
scores = {6000, 4500, 5001, 5000, 4200, 5800}
tick()
assert(stops == 1 and shown[1].value == 5067 and shown[2].value == 5100)
checkRank(1, 1)

selectRound(1, 0, 0)
prepare()
start()
scores = {4800, 4900, 5001, 4900}
tick()
assert(stops == 0 and shown[1].value == 4900 and shown[2].value == 4900)
complete = true
checkRank(1, 1)

selectRound(0, 0, 0)
prepare()
start()
scores = {5050, 4950}
tick()
assert(stops == 1)
checkRank(1, 2)

local function checkpoint(track, id, first, second, slot)
  line({track = track, line = id, endBeat = id * 40,
    singers = {{player = slot, score = first}, {player = slot + 1, score = second}}})
end

for _, duet in ipairs({0, 1}) do
  selectRound(duet, 1, 1)
  assert(prepare():find("MODE_TEAMHANDICAP_NAME", 1, true))
  start()
  checkpoint(1, 1, 3000, 2000, 1)
  if duet == 1 then checkpoint(2, 1, 3000, 2000, 3) end
  tick()
  assert(stops == 0 and shown[1].value == 3000 and shown[2].value == 2000)

  if duet == 1 then checkpoint(2, 2, 2050, 2950, 3) end
  checkpoint(1, 2, 2050, 2950, 1)
  tick()
  assert(stops == 0 and shown[1].value == 4845 and shown[2].value == 4950)

  checkpoint(1, 3, 0, 60, 1)
  if duet == 1 then checkpoint(2, 3, 0, 60, 3) end
  tick()
  assert(stops == 1 and shown[1].value == 4845 and shown[2].value == 5004)
  checkRank(2, 1)
end

-- Do not invent duet slots when a host cannot provide a real group mapping.
selectRound(1, 0, 0)
prepare()
start()
groupsAvailable = false
scores = {10000, 2000, 8000, 3000}
tick()
assert(stops == 0 and not shown)
finish()
assert(refusal == "void")

selectRound(1, 0, 0)
options.perfect_lines = 1
assert(prepare() == "PARTY_DUET_SURVIVAL_INCOMPATIBLE")
assert(refusal == "PARTY_DUET_SURVIVAL_INCOMPATIBLE")

-- A chart starting at 10s and ending at 50s reaches its halfway mark at 30s.
ScreenSing.GetPerformancePosition = function() return 0, 1, 1, 0, 10, 50 end
for _, earlyWinner in ipairs({false, true}) do
  selectRound(1, 0, 0)
  options.short_song = 1
  assert(prepare():find("MODE_SHORTSONG_NAME", 1, true))
  start()
  scores = earlyWinner and {5200, 4900, 5200, 4900} or {1300, 1200, 1100, 1200}
  line({track = 1, endSeconds = 29.9})
  tick()
  assert(stops == (earlyWinner and 1 or 0))
  if not earlyWinner then
    line({track = 2, endSeconds = 31})
    tick()
    assert(stops == 1 and shown[1].value == 1200 and shown[2].value == 1200)
  end
  tick()
  assert(stops == 1)
  checkRank(1, earlyWinner and 2 or 1)
  assert(not complete)
end

-- Overlay updates retain an old file with no second mode registration.
modes.TeamHandicap = nil
dofile("game/plugins/team-handicap.usdx")
assert(plugin_init() and not modes.TeamHandicap)

-- Modern hosts run the score target, handicap and presentation rules directly.
dofile("game/plugins/team-score-race.usdx")
local nativeConfig
Party.ConfigureSingingRules = function(count, cues, goal, handicap)
  nativeConfig = {count, cues, goal, handicap}
  voices = count
  return true
end
assert(plugin_init())
local fixed, handicapMode = modes.Until5000Team, modes.TeamHandicap
assert(fixed.PrepareRound and not fixed.OnSing)
assert(handicapMode.PrepareRound and not handicapMode.OnLine)
selectRound(0, 0, 0)
options.target = 7000
_G[fixed.PrepareRound]()
assert(nativeConfig[3] == 7000 and not nativeConfig[4])
_G[handicapMode.PrepareRound]()
assert(nativeConfig[3] == 10000 and nativeConfig[4])

selectRound(1, 1, 3)
assert(prepare():find("5000", 1, true))
assert(nativeConfig[1] == 2 and nativeConfig[2] == 3 and nativeConfig[3] == 5000 and nativeConfig[4])
local getTeams = Party.GetTeams
Party.GetTeams = function() error("Native race does not create Lua score rows") end
start()
Party.GetTeams = getTeams

selectRound(1, 1, 3)
options.short_song = 1
prepare()
assert(nativeConfig[1] == 2 and nativeConfig[2] == 3 and nativeConfig[3] == 0 and not nativeConfig[4])
start()
assert(settings == nil) -- Lua keeps score rules while the native host handles cues.
