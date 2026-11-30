-- Three voices per team, interleaved native slots and unequal individual scores.
local scoring = dofile("game/plugins/party-team-scores.lua")
local finish = dofile("game/plugins/party-round-finish.lua")
local groups = {{members = {2, 4, 6}}, {members = {1, 3, 5}}}
local raw = {4900, 10000, 5100, 2000, 5100, 3400}
Party = {GetSingerGroups = function() return groups end}
ScreenSing = {GetScores = function() return raw end}
local rows, source = {{}, {}}, {voices = 3}
local scores = scoring.values(source, rows)
assert(scores[1] == 5133 and scores[2] == 5033)
assert(rows[1].members == groups[1].members)
assert(finish.targetReached(scores, 5000))
assert(table.concat(finish.rank(scores, 5000), ",") == "1,1")

-- Missing readings stall the score update. Never silently drop a singer.
raw[6] = nil
assert(scoring.values(source, rows) == nil)
raw = nil
assert(scoring.values(source, rows) == nil)
for _, badSlot in ipairs({0, -1, 7, 1.5, 2}) do
  groups[1].members[3] = badSlot
  rows, source = {{}, {}}, {voices = 3}
  assert(not scoring.bind(source, rows) and not rows[1].members)
end
