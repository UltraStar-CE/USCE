local TeamScores = {}

function TeamScores.bind(source, rows)
  if source.groups then return true end
  local groups = type(Party.GetSingerGroups) == "function" and Party.GetSingerGroups() or nil
  if not groups or #groups == 0 then
    if source.voices > 1 then return false end
    groups = {}
    -- Stock Party assigns exactly one native singer slot per team in a solo round.
    for slot, team in ipairs(Party.GetTeams()) do groups[slot] = {name = team.Name, members = {slot}} end
  end
  if #groups ~= #rows then return false end
  local seen = {}
  for _, group in ipairs(groups) do
    if type(group.members) ~= "table" or #group.members ~= source.voices then return false end
    for _, slot in ipairs(group.members) do
      if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or
         slot > #rows * source.voices or seen[slot] then return false end
      seen[slot] = true
    end
  end
  for team, group in ipairs(groups) do rows[team].members = group.members end
  source.groups = groups
  return true
end

function TeamScores.values(source, rows)
  if not TeamScores.bind(source, rows) then return nil end
  local scores = {}
  local singerScores = not source.adjustedScore and ScreenSing.GetScores()
  if not source.adjustedScore and not singerScores then return nil end
  for team, group in ipairs(source.groups) do
    if source.adjustedScore then
      scores[team] = source.adjustedScore(team, #group.members)
    else
      local sum = 0
      for _, slot in ipairs(group.members) do
        if singerScores[slot] == nil then return nil end
        sum = sum + singerScores[slot]
      end
      scores[team] = math.floor(sum / #group.members)
    end
    if source.bonusScore then scores[team] = scores[team] + source.bonusScore(team) end
  end
  return scores
end

return TeamScores
