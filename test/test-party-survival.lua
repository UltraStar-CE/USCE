-- Run from the repository root with Lua.
local modes, options = {}, {}
local scores, live, places, shown, complete, stops, voided, checkpoints, draws
function register() end
function require() end
Usdx = {
  Translate = function(key) return key == "PARTY_SURVIVAL_OUT" and "OUT" or key end,
  LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end,
}
Party = {
  Register = function(definition) modes[definition.Name] = definition end,
  GetOption = function(key) return options[key] end,
  GetTeams = function() return {{Name = "Blue"}, {Name = "Gold"}, {Name = "Green"}} end,
  SetLineCheckpointEnabled = function(enabled) checkpoints = enabled end,
  SetRoundRanking = function(result) places = result end,
  VoidRound = function() voided = true end,
}
ScreenSing = {
  GetScores = function() return scores end,
  GetLiveRatings = function() return live end,
  GetScoredChartRange = function() return 20, 120 end,
  GetPerformanceComplete = function() return complete end,
  SetScoreRows = function(rows) shown = rows end,
  Finish = function() stops = stops + 1 end,
}

dofile("game/plugins/team-score-race.usdx")
assert(plugin_init())
local mode = modes.RandomTargetTeam
local before, loaded, tick, line, finish = _G[mode.BeforeSing], _G[mode.SongLoaded],
  _G[mode.OnSing], _G[mode.OnLine], _G[mode.AfterSing]
assert(mode.Options[7].key == "hold_the_line" and mode.Options[7].default == 0)
assert(mode.Options[8].key == "perfect_lines" and mode.Options[8].default == 0)
assert(not modes.Until5000Team.OnLine)

local function start(hold, perfect, roll)
  options = {hold_the_line = hold, perfect_lines = perfect, min_target = 1000, max_target = 9000}
  scores, live, places, shown, complete, stops, voided, draws = {0, 0, 0}, nil, nil, nil, false, 0, false, 0
  math.random = function()
    draws = draws + 1
    return assert(roll, "unexpected numeric target draw in survival")
  end
  local intro = _G[mode.PrepareRound]()
  before()
  loaded()
  return intro
end

local function perfectLine(id, first, second, third)
  line({track = 1, line = id, maximum = 1000,
    singers = {{player = 3, score = 1000, perfect = third},
      {player = 1, score = 1000, perfect = first}, {player = 2, score = 1000, perfect = second}}})
end

assert(start(0, 1) == "PARTY_PERFECT_LINES_INTRO" and checkpoints and draws == 0)
scores = {1000, 2600, 3000}
tick()
assert(stops == 0)
perfectLine(1, true, false, false)
assert(stops == 1 and shown[2].label == "Gold (OUT)" and shown[3].label == "Green (OUT)")
assert(scores[2] == 2600 and scores[3] == 3000)
finish()
assert(table.concat(places, ",") == "1,2,2" and not voided)

start(0, 1)
perfectLine(1, false, false, false)
finish()
assert(stops == 1 and table.concat(places, ",") == "1,1,1")

start(0, 1)
scores = {400, 300, 700}
perfectLine(1, true, true, false)
assert(stops == 0 and shown[3].value == 700)
scores = {600, 300, 800}
perfectLine(1, false, false, false) -- Duplicate is ignored.
perfectLine(2, true, false, true)
assert(stops == 1 and shown[3].value == 700 and scores[3] == 800)
finish()
assert(table.concat(places, ",") == "1,2,3")

start(0, 1)
perfectLine(1, true, true, true)
scores, complete = {400, 500, 500}, true
finish()
assert(stops == 0 and table.concat(places, ",") == "2,1,1")

start(0, 1)
perfectLine(1, false, true, true)
before() -- A restarted attempt clears eliminations without rerolling the rule.
assert(checkpoints and draws == 0)
scores = {0, 0, 0}
tick()
assert(shown[1].label == "Blue")
perfectLine(1, true, true, true)
finish()
assert(stops == 0 and voided and places == nil)

assert(start(1, 1, 0.75) == "PARTY_PERFECT_LINES_INTRO" and checkpoints and draws == 1)
finish()
assert(start(1, 1, 0.25) == "PARTY_HOLD_LINE_INTRO" and not checkpoints and draws == 1)
live = {{rating = 0, evaluated = false, beat = 100},
  {rating = 0, evaluated = true, beat = 100}, {rating = 0, evaluated = true, beat = 100}}
tick()
assert(stops == 0 and shown[1].label == "Blue")
live = {{rating = 0.5, evaluated = true, beat = 55},
  {rating = 0.2, evaluated = true, beat = 55}, {rating = 0.4, evaluated = true, beat = 55}}
tick()
assert(stops == 1 and shown[2].label == "Gold (OUT)" and shown[3].label == "Green (OUT)")
finish()
assert(table.concat(places, ",") == "1,2,2")

assert(start(1, 0) == "PARTY_HOLD_LINE_INTRO" and not checkpoints and draws == 0)
live = {{rating = 1, evaluated = true, beat = 110},
  {rating = 1, evaluated = true, beat = 110}, {rating = 1, evaluated = true, beat = 110}}
tick()
scores, complete = {10000, 10000, 9000}, true
finish()
assert(stops == 0 and table.concat(places, ",") == "1,1,2")

start(0, 1)
complete = true
perfectLine(1, true, false, false)
finish()
assert(stops == 0 and table.concat(places, ",") == "1,2,2")
