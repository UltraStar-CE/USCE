-- Run from the repository root with Lua.
local choir = assert(loadfile("game/plugins/party-choir.lua"))()
local function line(index, lyric, noteType, scored)
  return {StartSeconds = index * 5, EndSeconds = index * 5 + 2, Lyric = lyric,
    Notes = {{NoteType = noteType or 1}}, Scored = scored ~= false}
end
local chart = {}
for index = 1, 100 do chart[index] = line(index, "Line " .. index) end
chart[20], chart[30] = line(20, "Sing, together!"), line(30, "SING together")
chart[35] = line(35, "Golden line", 4)
chart[40] = line(40, "Sing together", 2, false)
local timeline = choir.plan(chart, function() return 0 end)
assert(#timeline == 5)
local selected = {}
for _, cue in ipairs(timeline) do selected[cue.first / 5] = true end
assert(selected[20] and selected[30] and selected[35] and not selected[40])
local refrain = choir.plan({line(1, "Refrain"), line(2, "Refrain"), line(3, "Golden", 2)},
  function() return 0 end)
assert(#refrain == 1 and refrain[1].first == 10, "prefer the refrain the audience has already heard")
local slots = {}
for index = 1, 40 do slots[index] = line(index, "Unique " .. index) end
assert(#choir.plan(slots, function() return 0.98 end) == 4)
assert(#choir.plan(chart, function() return 0.98 end) == 10)
assert(#choir.plan({line(1, "Unscored", 2, false)}, function() error("No draws needed") end) == 0)
local overlapping = {}
for index = 1, 100 do
  overlapping[index] = {Scored = true, StartSeconds = index / 100, EndSeconds = index / 100 + 2}
end
assert(#choir.plan(overlapping, function() return 0 end) == 1)

local state = {timeline = {{warning = 3.25, first = 5, last = 7}}}
local seen = {}
local function record(phase) seen[#seen + 1] = phase or "clear" end
choir.update(state, 2, 1, record)
choir.update(state, 3.25, 1, record)
choir.update(state, 3.5, 1, record)
choir.update(state, 5, 1, record)
choir.update(state, 6, 1, record)
choir.update(state, 6, 2, record)
choir.update(state, 7, 2, record)
choir.clear(state, record)
assert(table.concat(seen, ",") == "ready,sing,clear,sing,clear")

local phones = {{id="blue", team=1, slot=3}, {id="red-a", team=2, slot=4}, {id="red-b", team=2, slot=5}}
local bonus = choir.newBonus(phones, 2, 2, 500)
assert(not choir.settle(bonus, 0, {blue=true}))
assert(choir.settle(bonus, 1, {blue=true, ["red-a"]=true, ["red-b"]=true, spectator=true, activeSinger=true}))
assert(choir.points(bonus, 1) == 250 and choir.points(bonus, 2) == 250)
assert(not choir.settle(bonus, 1, {blue=true}))
assert(choir.settle(bonus, 2, {["red-a"]=true, ["red-b"]=false, spectator=true}))
assert(choir.points(bonus, 1) == 250 and choir.points(bonus, 2) == 375, "missing phone stays in denominator")

local measured = {phones=phones, samples={{time=3.1,tone=21,first=3}}, bonus=choir.newBonus(phones, 2, 1, 500)}
local function read(id, slot, time)
  if id == "blue" then return time < 3 and 20 or 110, 9 end
  if id == "red-a" then return 100, 9 end  -- same pitch in ambient baseline
  return nil                          -- disconnected
end
choir.observe(measured, 3.31, 1, read)
assert(choir.points(measured.bonus, 1) == 0)
choir.observe(measured, 3.40, 1, read)
assert(choir.points(measured.bonus, 1) == 500, "quiet measured singing may qualify")
assert(choir.points(measured.bonus, 2) == 0, "steady same-pitch bleed and missing audio carry no credit")
choir.observe(measured, 3.40, 2, read)
assert(measured.bonus == nil and measured.invalid, "seeking cannot carry a choir bonus")
local mapped = choir.pitchSamples({{
  Start=10, End=14, Notes={{NoteType=1,Tone=9,Start=10,Length=2},{NoteType=0,Tone=3,Start=12,Length=2}}
}}, {{first=6,last=8,warning=4.25,chartIndex=1}})
assert(#mapped == 4 and mapped[1].time > 6 and mapped[4].time < 7 and mapped[4].tone == 9)

local options, mode, now, playback, show, remote, rank, draws, reads = {}, nil, 0, 1, {}, {}, nil, 0, 0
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
  SetRoundRanking = function(result) rank = table.concat(result, ",") end,
}
ScreenSing = {
  GetScores = function() return {4876, 3928} end,
  SetScoreRows = function(rows) assert(rows[1].value == 4876 and rows[2].value == 3928) end,
  GetPerformanceComplete = function() return true end,
  GetPerformancePosition = function() return now * 8, playback, 17, now end,
  GetSongLines = function() reads = reads + 1; return {line(1, "First choir line")} end,
  ShowMessage = function(label) show[#show + 1] = label or "clear" end,
  SetAudienceCue = function(phase, label) remote[#remote + 1] = phase or "clear"; assert(label == show[#show] or not phase) end,
}
local savedRandom = math.random
math.random = function() draws = draws + 1; return 0 end
dofile("game/plugins/team-score-race.usdx")
assert(plugin_init())
local setting
for _, option in ipairs(mode.Options) do
  if option.key == "choir" then setting = option end
end
assert(setting and setting.default == 0)

options = {min_target = 10000, max_target = 10000, choir = 0}
_G[mode.PrepareRound]()
_G[mode.BeforeSing]()
_G[mode.SongLoaded]()
now = 6
_G[mode.OnSing]()
_G[mode.AfterSing]()
assert(#show == 0 and #remote == 0 and reads == 0)
local withoutChoir = rank

options.choir = 1
assert(_G[mode.PrepareRound]():find("PARTY_OPTION_CHOIR", 1, true))
_G[mode.BeforeSing]()
_G[mode.SongLoaded]()
local initialDraws = draws
now = 3.3
_G[mode.OnSing]()
now = 5
_G[mode.OnSing]()
playback = 2
_G[mode.BeforeSing]()
_G[mode.SongLoaded]()
_G[mode.OnSing]()
_G[mode.AfterSing]()
assert(reads == 1 and draws == initialDraws)
assert(table.concat(remote, ",") == "ready,sing,clear,sing,clear")
assert(table.concat(show, ",") == "PARTY_CHOIR_READY,PARTY_CHOIR_SING,clear,PARTY_CHOIR_SING,clear")
assert(rank == withoutChoir and rank == "1,2")
math.random = savedRandom
assert(not choir.newBonus({phones[1]}, 2, 1, 500), "every team needs phones when the bonus roster freezes")
local lateNote = {
  phones = phones,
  samples = {{time=4.2,tone=21,first=3}},
  bonus = choir.newBonus(phones, 2, 1, 500),
}
local function capture(id, slot, sampleTime)
  if slot ~= 3 or id ~= "blue" then return end
  if sampleTime < 3 then return 0 end
  return 100, 9
end
choir.observe(lateNote, 3.1, 1, capture)
choir.observe(lateNote, 4.5, 1, function(id, slot, sampleTime)
  assert(sampleTime >= 3, "capture the baseline before it leaves history")
  return capture(id, slot, sampleTime)
end)
assert(choir.points(lateNote.bonus, 1) == 500 and choir.points(lateNote.bonus, 2) == 0)

local exactTiming = choir.pitchSamples({{
  Start=0, End=10,
  Notes={{Start=5, Length=3, Tone=20, NoteType=1, StartSeconds=7, EndSeconds=7.2}},
}}, {{first=5, last=10, warning=3.25, chartIndex=1}})
assert(#exactTiming == 1 and math.abs(exactTiming[1].time - 7.1) < 1e-8)

-- Blue's first singer is slot 4 on voice 3. Red's is slot 1 on voice 2.
-- Neither group's target can be recovered from its team number or slot order.
local requested, cues, scoredRows, scoredReads = {}, {}, nil, {}
local chartBySlot = {
  [4] = {3, {{Start=0, End=8, StartSeconds=5, EndSeconds=6,
    Scored=true, Lyric="Blue phrase",
    Notes={{NoteType=1, Tone=21, Start=0, Length=8, StartSeconds=5.1, EndSeconds=5.4}}}}},
  [1] = {2, {{Start=0, End=8, StartSeconds=9, EndSeconds=10,
    Scored=true, Lyric="Red phrase",
    Notes={{NoteType=1, Tone=28, Start=0, Length=8, StartSeconds=9.6, EndSeconds=9.9}}}}},
}
Party.GetSingerGroups = function()
  return {{name="Blue", members={4, 2}, singers={"B1", "B2"}},
    {name="Red", members={1, 3}, singers={"R1", "R2"}}}
end
ScreenSing.GetSongLines = function() error("the default chart is not the main singer's track") end
ScreenSing.GetSingerSongLines = function(slot)
  requested[#requested + 1] = slot
  local entry = assert(chartBySlot[slot])
  return entry[2], entry[1]
end
ScreenSing.SupportsScoredChoir = function() return true end
ScreenSing.GetChoirPhones = function() return phones end
ScreenSing.GetScores = function() return {1000, 1000, 1000, 1000} end
ScreenSing.SetScoreRows = function(result) scoredRows = result end
ScreenSing.SetAudienceCue = function(phase, label, team)
  assert(team == 1 or team == 2)
  cues[#cues + 1] = team .. ":" .. (phase or "clear")
end
ScreenSing.ReadChoirWindow = function(id, slot, time)
  scoredReads[#scoredReads + 1] = {id=id, time=time}
  if id == "blue" then
    assert(time > 4.7 and time < 5.4)
    return time < 5 and 10 or 110, 9
  end
  assert(time > 8.7 and time < 9.9)
  if id == "red-a" then return time < 9 and 10 or 110, 4 end
  -- Red's other spectator sings the Blue voice at the right Red cue time.
  return time < 9 and 10 or 110, 9
end

local function runTeamChoir(scoring)
  options = {min_target=10000, max_target=10000, choir=scoring, team_voices=2}
  requested, cues, scoredReads = {}, {}, {}
  _G[mode.PrepareRound]()
  _G[mode.BeforeSing]()
  _G[mode.SongLoaded]()
  assert(#requested == 0, "voice assignments are applied after SongLoaded")
  for _, second in ipairs({3.25, 5.05, 5.54, 6, 7.25, 9.05, 9.6, 10.04}) do
    now = second
    _G[mode.OnSing]()
  end
  assert(table.concat(requested, ",") == "4,1")
  assert(table.concat(cues, ",") == "1:ready,1:sing,1:clear,2:ready,2:sing,2:clear")
  _G[mode.AfterSing]()
end

Party.SetTeamVoices = function(voices) assert(voices == 2) end
runTeamChoir(1)
assert(#scoredReads == 0)
runTeamChoir(2)
assert(#scoredReads == 6, "each spectator gets only a baseline and a sample from their team's track")
assert(math.abs(scoredReads[2].time - 5.25) < 1e-8)
assert(math.abs(scoredReads[5].time - 9.75) < 1e-8)
assert(scoredRows[1].choirBonus == 500 and scoredRows[2].choirBonus == 250)

print("Party choir planner, cue lifecycle and independent scoring passed.")
