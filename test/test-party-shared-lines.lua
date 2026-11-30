-- Run from the repository root with Lua.
local phrases = assert(loadfile("game/plugins/party-choir.lua"))()

local function line(index, lyric, noteType, scored)
  return {StartSeconds = index * 5, EndSeconds = index * 5 + 2, Lyric = lyric,
    Notes = {{NoteType = noteType or 1}}, Scored = scored ~= false}
end

local chart = {line(1, "   "), line(2, "Refrain"), line(3, "Gold", 2),
  line(4, "refrain!"), line(5, "Refrain", 1, false), line(6, "Ordinary")}
local timeline = phrases.plan(chart, function() return 0 end, true)
assert(#timeline == 2 and timeline[1].chartIndex == 2 and timeline[2].chartIndex == 4)
timeline = phrases.plan({chart[1], chart[3], chart[6]}, function() return 0 end, true)
assert(#timeline == 1 and timeline[1].chartIndex == 2)
assert(#phrases.plan({chart[1], chart[5]}, function() error("No eligible phrases") end, true) == 0)
assert(#phrases.plan({chart[6]}, function() return 0 end, true) == 1)

local ordinary = {}
for index = 1, 20 do ordinary[index] = line(index, "Ordinary " .. index) end
assert(#phrases.plan(ordinary, function() return 0 end, true) == 1)
timeline = phrases.plan(ordinary, function() return 0.99 end, true)
assert(#timeline == 2 and timeline[1].chartIndex ~= timeline[2].chartIndex)

-- Golden rap is golden for sharing, even though it has no target pitch for choir.
timeline = phrases.plan({chart[6], line(7, "Gold rap", 4)}, function() return 0 end, true)
assert(#timeline == 1 and timeline[1].chartIndex == 2)

local options, mode, rows, rank, now, cues, finished = {shared_lines=1}, nil, nil, nil, 0, {}, false
local assigned = 2
function register() end
function require() end
Usdx = {
  Translate = function(key) return key end,
  LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end,
}
Party = {
  Register = function(definition) if definition.Name == "RandomTargetTeam" then mode = definition end end,
  GetOption = function(key) return options[key] end,
  GetTeams = function() return {{Name = "Blue"}, {Name = "Red"}} end,
  GetSingerGroups = function() return {{members={1, 2}}, {members={3, 4}}} end,
  SetSharedLines = function() return assigned end,
  SetLineCheckpointEnabled = function(enabled) assert(enabled) end,
  SetRoundRanking = function(result) rank = table.concat(result, ",") end,
}
ScreenSing = {
  GetScores = function() error("Shared lines use settled phrase scores") end,
  SetScoreRows = function(current) rows = current end,
  GetPerformanceComplete = function() return finished end,
  GetPerformancePosition = function() return 0, 1, 17, now end,
  GetSongLines = function() return chart end,
  ShowMessage = function(label) cues[#cues + 1] = label or "clear" end,
}
options.min_target, options.max_target = 10000, 10000
dofile("game/plugins/team-score-race.usdx")
assert(plugin_init())
assert(_G[mode.PrepareRound]():find("PARTY_OPTION_SHARED_LINES", 1, true))
_G[mode.BeforeSing]()
_G[mode.SongLoaded]()

local function settle(index, blue, blueExtra, red, redExtra)
  _G[mode.OnLine]({line=index, track=1, singers={
    {player=1, exactScore=blue}, {player=2, exactScore=blueExtra},
    {player=3, exactScore=red}, {player=4, exactScore=redExtra},
  }})
  _G[mode.OnSing]()
end

-- A second microphone does not multiply the score. Its ordinary phrases are ignored.
settle(1, 500, 900, 400, 900)
assert(rows[1].value == 500 and rows[2].value == 400)
now = 8.5
_G[mode.OnSing]()
now = 10
_G[mode.OnSing]()
settle(2, 0, 800, 700, 700)
assert(rows[1].value == 900 and rows[2].value == 1100)
settle(2, 999, 999, 999, 999)
assert(rows[1].value == 900 and rows[2].value == 1100)
now = 13
_G[mode.OnSing]()
assert(table.concat(cues, ",") == "PARTY_SHARED_LINES_READY,PARTY_SHARED_LINES_SING,clear")
finished = true
_G[mode.AfterSing]()
assert(rank == "2,1")
assigned = nil
assert(_G[mode.PrepareRound]():find("PARTY_SHARED_LINES_UNAVAILABLE", 1, true))
print("Party shared line phrase priority, cue lifecycle and fair scoring passed.")
