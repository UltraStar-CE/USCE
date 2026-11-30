-- Team scores accumulate in tenths. The sole leader earns nine tenths
-- per point from the next checkpoint; tied leaders earn the full amount.
local Handicap = {}

function Handicap.new(teamCount)
  local points = {}
  for team = 1, teamCount do points[team] = 0 end
  return {points = points, pending = {}, lastLine = {}, evaluated = false}
end

function Handicap.queue(state, groups, event)
  if event.line <= (state.lastLine[event.track] or 0) then return end
  local bySinger, totals = {}, {}
  for _, singer in ipairs(event.singers) do bySinger[singer.player] = singer.score end
  for team, group in ipairs(groups) do
    local total, present = 0, false
    for _, slot in ipairs(group.members) do
      if bySinger[slot] ~= nil then total, present = total + bySinger[slot], true end
    end
    if not present then return end
    totals[team] = total
  end
  state.lastLine[event.track] = event.line
  local beat = event.endBeat or event.line
  local pending = state.pending[beat]
  if pending then
    for team, value in ipairs(totals) do pending[team] = pending[team] + value end
  else
    state.pending[beat] = totals
  end
end

function Handicap.drain(state, groups, eliminated, checkpoint)
  if next(state.pending) == nil then return end
  local beats = {}
  for beat in pairs(state.pending) do beats[#beats + 1] = beat end
  table.sort(beats)
  for _, beat in ipairs(beats) do
    local leader, lead, tied
    for team, points in ipairs(state.points) do
      if not eliminated or not eliminated[team] then
        local value = points / #groups[team].members
        if not lead or value > lead then leader, lead, tied = team, value, false
        elseif value == lead then tied = true end
      end
    end
    if tied then leader = nil end
    for team, value in ipairs(state.pending[beat]) do
      state.points[team] = state.points[team] + (team == leader and 9 or 10) * value
    end
    state.pending[beat], state.evaluated = nil, true
    if checkpoint and checkpoint() then break end
  end
end

function Handicap.score(state, team, singerCount)
  return math.floor(state.points[team] / (10 * singerCount))
end

return Handicap
