-- In the game this uses the native song library transliteration.
local native = Usdx and Usdx.Transliterate
Usdx = Usdx or {Transliterate = function(text) return text end}
local Quiz = native and assert(Usdx.LoadPluginModule("party-guess-song")) or
  assert(loadfile("game/plugins/party-guess-song.lua"))()
local teams = {phone1 = "Blue", phone2 = "Blue", phone3 = "Red"}
local song = {artist = "AC/DC", title = "T.N.T."}
local fields = {"artist", "title"}
local function phase(ms, backing, clue, points)
  local actual, award = Quiz.phase(ms, backing)
  assert(actual == clue and award == points)
end
phase(-1, true, nil, 0)
phase(14999, true, "melody", 3)
phase(15000, true, "instrumental", 2)
phase(29999, false, "melody", 3)
phase(30000, true, "full", 1)
phase(59999, false, "full", 1)
phase(60000, true, nil, 0)

local round = assert(Quiz.new(song, fields, teams, true))
local function submit(player, guesses, ms, expected)
  assert(table.concat(Quiz.guess(round, player, guesses, ms), ",") == expected)
end
submit("spectator", song, 4000, "")
submit("phone1", {artist = "wrong", title = "t n t"}, 14999, "title")
submit("phone2", {title = "tnt"}, 14999, "title")
submit("phone1", {title = "TNT"}, 15000, "") -- reconnect under the same player ID
submit("phone2", {artist = "ac dc"}, 15000, "artist")
submit("phone1", {artist = "ac/dc"}, 53000, "artist")
submit("phone3", {artist = "AC/DC"}, 59999, "artist")
submit("phone3", {title = "TNT"}, 60000, "")
local scores = Quiz.scores(round)
assert(scores.Blue == 5 and scores.Red == 1)

round = assert(Quiz.new(song, {"artist"}, teams, false))
submit("phone1", song, 29000, "artist")
assert(Quiz.scores(round).Blue == 3 and Quiz.scores(round).Red == 0)
assert(not Quiz.new({title = "!!"}, {"title"}, teams, true))

-- Each couch team uses one local participant ID and its time at the buzzer.
-- Masked text is submitted through the same fields as phone answers.
local couch = assert(Quiz.new(song, fields, {["local-team-1"] = 1, ["local-team-2"] = 2}, true))
assert(table.concat(Quiz.guess(couch, "local-team-1", {title = "tnt"}, 14999), ",") == "title")
assert(table.concat(Quiz.guess(couch, "local-team-2", {artist = "AC DC"}, 14999), ",") == "artist")
assert(Quiz.scores(couch)[1] == 3 and Quiz.scores(couch)[2] == 3)
-- A new song clears both per-field locks and the per-song awards.
couch = assert(Quiz.new(song, fields, {["local-team-1"] = 1, ["local-team-2"] = 2}, true))
assert(Quiz.scores(couch)[1] == 0 and Quiz.scores(couch)[2] == 0)
assert(Quiz.guess(couch, "local-team-1", song, 30000)[1] == "artist")
assert(Quiz.scores(couch)[1] == 2 and Quiz.scores(couch)[2] == 0)

if native then
  round = assert(Quiz.new({artist = "Beyoncé"}, {"artist"}, teams, false))
  submit("phone1", {artist = "BEYONCE"}, 0, "artist")
else
  local mode
  function register() end
  function require() end
  Usdx.LoadPluginModule = function(name) return assert(loadfile("game/plugins/" .. name .. ".lua"))() end
  Party = {Register = function(info) mode = info end}
  dofile("game/plugins/guess-song.usdx")
  assert(plugin_init() and not mode)
  Party.SupportsPrivateQuiz = function() return true end
  assert(plugin_init() and mode.PrivateQuiz)
  assert(_G[mode.QuizStart]({artist = "AC/DC", fields = {"artist"}, teamsByPlayerId = teams, hasInstrumental = false}))
  assert(_G[mode.QuizPhase](20000) == "melody")
  assert(_G[mode.QuizGuess]("phone2", {artist = "ACDC"}, 20000)[1] == "artist")
  assert(_G[mode.QuizScores]().Blue == 3)
  -- The next song gets a fresh set of awards and private field locks.
  assert(_G[mode.QuizStart]({title = "TNT", fields = {"title"}, teamsByPlayerId = teams, hasInstrumental = true}))
  assert(_G[mode.QuizScores]().Blue == 0 and _G[mode.QuizPhase](20000) == "instrumental")
end
