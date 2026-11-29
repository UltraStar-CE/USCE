-- Run from the repository root with Lua.
local mode, target, scores, places, stops, complete, voided
function register() end
function require() end
Party = {
  Register = function(definition) mode = definition end,
  GetOption = function(key) assert(key == "target"); return target end,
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
dofile("game/plugins/team-score-race.usdx")
assert(plugin_init() and mode.Options[1].default == 5000)

local function start(goal)
  target, stops, places, complete, voided = goal, 0, nil, false, false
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
