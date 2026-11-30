-- Run from the repository root with Lua.
local mode, rows, updates, ranking, voided, complete
local function SetRows(value)
  rows, updates = value, updates + 1
end
function register() end
function require() end
Usdx = {LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end}
Party = {
  Register = function(definition) if definition.Name == "TeamHandicap" then mode = definition end end,
  GetTeams = function() return {{Name = "Blue"}, {Name = "Gold"}} end,
  SetRoundRanking = function(value) ranking = value end,
  VoidRound = function() voided = true end,
}
ScreenSing = {
  GetPerformanceComplete = function() return complete end,
  SetScoreRows = SetRows,
}

dofile("game/plugins/team-score-race.usdx")
assert(plugin_init() and mode.TeamCount[1] == 2 and mode.RawHighscores)

local function StartRound()
  rows, updates, ranking, voided, complete = nil, 0, nil, false, true
  _G[mode.BeforeSing]()
  _G[mode.OnSing]()
  assert(updates == 1 and rows[1].label == "Blue" and rows[2].label == "Gold")
  assert(rows[1].value == 0 and rows[2].value == 0)
  assert(rows[1].color == nil and rows[2].color == nil)
end

local function Line(id, first, second, track)
  _G[mode.OnLine]({track = track or 1, line = id, endBeat = id * 16, maximum = 2000,
    singers = {{player = 2, score = second}, {player = 1, score = first}}})
end

local function AssertValues(first, second)
  assert(rows[1].value == first and rows[2].value == second)
  assert(rows[1].maximum == rows[2].maximum and rows[1].members[1] == 1 and rows[2].members[1] == 2)
end

StartRound()
Line(1, 1000, 800)
AssertValues(1000, 800)
Line(1, 2000, 2000)
Line(2, 2000, 2000, 2)
_G[mode.OnSing]()
assert(updates == 2)
Line(2, 1000, 1100)
AssertValues(1900, 1900)
Line(3, 100, 150)
AssertValues(2000, 2050)
_G[mode.AfterSing]()
assert(not voided and ranking[1] == 2 and ranking[2] == 1)

StartRound()
Line(1, 800, 800)
Line(2, 900, 800)
Line(3, 400, 300)
AssertValues(2060, 1900)
_G[mode.AfterSing]()
assert(not voided and ranking[1] == 1 and ranking[2] == 2)

StartRound()
Line(1, 100, 100)
_G[mode.AfterSing]()
assert(not voided and ranking[1] == 1 and ranking[2] == 1)

StartRound()
Line(1, 500, 0)
complete = false
_G[mode.AfterSing]()
assert(voided and ranking == nil)

StartRound()
Line(1, 1000, 10)
StartRound()
Line(1, 1, 1)
AssertValues(1, 1)
Line(2, 1, 0)
Line(3, 1, 1)
AssertValues(2, 2)
_G[mode.AfterSing]()
assert(not voided and ranking[1] == 1 and ranking[2] == 1)

StartRound()
Line(1, 1, 0)
Line(2, 1, 1)
AssertValues(1, 1)
Line(3, 10, 10)
AssertValues(10, 11)
_G[mode.AfterSing]()
assert(not voided and ranking[1] == 2 and ranking[2] == 1)

mode = nil
ScreenSing.SetScoreRows = nil
assert(plugin_init() and mode == nil)
