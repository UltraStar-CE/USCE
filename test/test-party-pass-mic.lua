local pass = assert(loadfile("game/plugins/party-pass-mic.lua"))()
local function line(beat, time, firstType)
  return {Scored = firstType ~= 0, Start = beat, End = beat + 4, StartSeconds = time, EndSeconds = time + 2,
    Notes = {{Start = beat, Length = 2, NoteType = 0}, {Start = beat + 2, Length = 2, NoteType = firstType}}}
end

assert(#pass.phraseStarts({}) == 0)
assert(#pass.phraseStarts({line(0, 0, 0)}) == 0)
local chart = {line(12, 6, 4), line(0, 0, 1), line(8, 4, 0), line(6, 3, 2), line(6, 3, 1)}
local starts = pass.phraseStarts(chart)
assert(#starts == 3 and starts[1] == 1 and starts[2] == 4 and starts[3] == 7)
local phrase, warning, deadline = pass.at(starts, 0.9)
assert(phrase == 1 and not warning and deadline == nil)
phrase, warning, deadline = pass.at(starts, 3)
assert(phrase == 1 and warning and deadline == 4)
assert(pass.at(starts, 3.999) == 1 and pass.at(starts, 4) == 2)
assert(pass.singer({"A", "B"}, 3) == "A" and pass.singer({"X", "Y", "Z"}, 3) == "Z")

local currentMode, scores, ranked
local captions, messages = {}, {}
local warningEnd, warningDuration
local time, revision = 0, 1
local song, clip, count, ending = 1
local roster = {{"A", "B"}, {"X", "Y", "Z"}}
local options = {pass_mic = 1, min_target = 10000, max_target = 10000}
function register() end
function require() end
Usdx = {
  LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end,
  Translate = function(key) return key == "PARTY_PASS_MIC_NEXT" and "Next: {names}" or key end
}
Party = {
  Register = function(mode) if mode.Name == "RandomTargetTeam" then currentMode = mode end end,
  GetOption = function(key) return options[key] end,
  GetTeams = function() return {{Name = "Blue"}, {Name = "Red"}} end,
  GetPassMicRoster = function() return roster end,
  SetRoundRanking = function(result) ranked = result end,
}
ScreenSing = {
  ShowMessage = function(message, ending, duration)
    messages[#messages+1] = message or "clear"
    warningEnd, warningDuration = ending, duration
  end,
  GetPerformancePosition = function() return time, revision, song, time, 0, ending, clip, count end,
  GetSongLines = function() return chart end,
  GetPerformanceComplete = function() return true end,
  GetScores = function() return {321,123} end,
  SetScoreRows = function(rows)
    captions = {rows[1].label, rows[2].label}
    scores = {rows[1].value, rows[2].value}
  end
}
dofile("game/plugins/team-score-race.usdx")
assert(plugin_init())
assert(_G[currentMode.PrepareRound]():find("PARTY_PASS_MIC", 1, true))
_G[currentMode.BeforeSing]()
_G[currentMode.SongLoaded]()
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / A" and captions[2] == "Red / X")
assert(warningEnd == nil and warningDuration == nil)
time = 2.24
_G[currentMode.OnSing]()
assert(warningEnd == nil and warningDuration == nil)
time = 2.25
_G[currentMode.OnSing]()
assert(warningEnd == 4 and warningDuration == 1.75)
local messageCount = #messages
time = 3
_G[currentMode.OnSing]()
assert(messages[#messages] == "Next: B / Y")
assert(#messages == messageCount, "the native view advances the bar without repeating the message")
assert(captions[1] == "Blue / A")
time = 4
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / B" and captions[2] == "Red / Y")
assert(messages[#messages] == "clear")
assert(warningEnd == nil and warningDuration == nil)
time = 7
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / A" and captions[2] == "Red / Z")
time, revision = 4, 2
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / B" and captions[2] == "Red / Y")
time, revision = 0, 3
_G[currentMode.BeforeSing]()
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / A" and captions[2] == "Red / X")
assert(scores[1] == 321 and scores[2] == 123)
_G[currentMode.AfterSing]()
assert(ranked[1] == 1 and ranked[2] == 2)
roster = {{"A", "B"}, {"Phone owner"}}
options.pass_mic = 0
for medley = 1, 2 do
  options.pass_medley = medley
  song, clip, count, ending, time = 1, 1, 3, 10, 0
  _G[currentMode.PrepareRound]()
  _G[currentMode.BeforeSing]()
  _G[currentMode.SongLoaded]()
  _G[currentMode.OnSing]()
  assert(captions[1] == "Blue / A" and captions[2] == "Red / Phone owner")
  time = 9.5
  _G[currentMode.OnSing]()
  assert(messages[#messages] == "Next: B")
  assert(warningEnd == 10 and warningDuration == 1.75)
  time = 10
  _G[currentMode.OnSing]()
  assert(messages[#messages] == "clear" and warningEnd == nil)
  song, clip, time = 2, 2, 0
  _G[currentMode.SongLoaded]()
  _G[currentMode.OnSing]()
  assert(captions[1] == "Blue / B" and captions[2] == "Red / Phone owner")
  assert(messages[#messages] == "clear")
  song, clip, time = 3, 3, 9.5
  _G[currentMode.SongLoaded]()
  _G[currentMode.OnSing]()
  assert(messages[#messages] == "clear" and warningEnd == nil)
  _G[currentMode.AfterSing]()
end

-- New hosts supply the authored handoff timeline. The Lua composer combines
-- its warning with other cues and refreshes presentation without reading the chart.
local nativePhrase, nativeEnd, nativeDuration = 1
ScreenSing.GetPassMicTiming = function() return nativePhrase, nativeEnd, nativeDuration end
ScreenSing.GetSongLines = function() error("Native handoff should not request a second timeline") end
roster = {{"A", "B"}, {"Phone owner"}}
options.pass_medley, options.pass_mic = 0, 1
song, clip, time = 4, nil, 0
_G[currentMode.PrepareRound]()
_G[currentMode.BeforeSing]()
_G[currentMode.SongLoaded]()
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / A" and captions[2] == "Red / Phone owner")
nativeEnd, nativeDuration = 12.25, 1.75
_G[currentMode.OnSing]()
assert(messages[#messages] == "Next: B" and warningEnd == 12.25 and warningDuration == 1.75)
nativePhrase, nativeEnd, nativeDuration = 2, nil, nil
_G[currentMode.OnSing]()
assert(captions[1] == "Blue / B" and captions[2] == "Red / Phone owner")
assert(messages[#messages] == "clear")
_G[currentMode.AfterSing]()
print("Pass the Mic phrase timing and mixed phone/cable rotations for both medleys passed.")
