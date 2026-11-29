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
  Translate = function(key)
    if key == "PARTY_RACE_FULL_INTRO" then return "Sing the full song" end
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
-- Sample bin midpoints to verify the host's 5000..Full distribution exactly.
local counts = {}
for i = 0, 199 do
  local intro = prepare(5000, 10000, (i + 0.5) / 200)
  counts[intro] = (counts[intro] or 0) + 1
end
assert(counts["Sing the full song"] == 150)
for goal = 5000, 9000, 1000 do
  assert(counts["First to " .. goal .. " wins"] == 10)
end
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

math.random = originalRandom
