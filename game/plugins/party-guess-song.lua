-- Private round state on the game host. Only the reveal contains the answer.
local Quiz = {}

function Quiz.phase(elapsedMs, hasInstrumental)
  if type(elapsedMs) ~= "number" or not (elapsedMs >= 0 and elapsedMs < 60000) then
    return nil, 0
  end
  if elapsedMs >= 30000 then return "full", 1 end
  if hasInstrumental and elapsedMs >= 15000 then return "instrumental", 2 end
  return "melody", 3
end

local function answerKey(text)
  if type(text) ~= "string" then return "" end
  return (Usdx.Transliterate(text):lower():gsub("[^a-z0-9]", ""))
end

function Quiz.new(song, fields, teamsByPlayerId, hasInstrumental)
  local state = {answers = {}, teams = {}, locked = {}, awards = {}, instrumental = hasInstrumental}
  for _, field in ipairs(fields) do
    if field ~= "artist" and field ~= "title" then return nil end
    local key = answerKey(song[field])
    if key == "" then return nil end
    state.answers[field] = key
  end
  if not next(state.answers) then return nil end
  for player, team in pairs(teamsByPlayerId) do
    state.teams[player] = team
    state.awards[team] = {}
  end
  return state
end

function Quiz.guess(state, player, fields, elapsedMs)
  local _, points = Quiz.phase(elapsedMs, state.instrumental)
  local team = state.teams[player]
  local accepted = {}
  if not team or points == 0 or type(fields) ~= "table" then return accepted end
  local locked = state.locked[player] or {}
  for _, field in ipairs({"artist", "title"}) do
    if state.answers[field] and not locked[field] and answerKey(fields[field]) == state.answers[field] then
      locked[field] = true
      accepted[#accepted + 1] = field
      -- Credit each field once per team; another teammate can solve the other field.
      state.awards[team][field] = math.max(state.awards[team][field] or 0, points)
    end
  end
  state.locked[player] = locked
  return accepted
end

function Quiz.scores(state)
  local totals = {}
  for team, fields in pairs(state.awards) do totals[team] = (fields.artist or 0) + (fields.title or 0) end
  return totals
end

return Quiz
