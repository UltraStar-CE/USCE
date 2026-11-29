local Finish = {full = 10000}
local full, step = Finish.full, 1000

function Finish.drawTarget(minimum, maximum)
  local first = math.max(step, minimum)
  local last = math.max(first, maximum)
  if first == last then return first end
  local draw = math.random()
  if last == full then
    local fullChance = 0.5 + 0.5 * minimum / full
    if draw < fullChance then return full end
    draw = (draw - fullChance) / (1 - fullChance)
    last = full - step
  end
  local count = (last - first) / step + 1
  return first + step * math.min(count - 1, math.floor(draw * count))
end

function Finish.targetReached(scores, target)
  if target == full then return false end
  for _, score in ipairs(scores) do
    if score >= target then return true end
  end
  return false
end

function Finish.pastHalfway(lineEnd, first, last)
  return first and last and last > first and lineEnd >= (first + last) / 2
end

local function scoreLevel(points, target)
  if target == full then return points end
  return math.min(points, target)
end

-- Teams crossing in the same sample share first, regardless of overshoot.
-- All other teams rank by distinct scores, as in ordinary Party singing.
function Finish.rank(scores, target)
  local levels, levelSeen = {}, {}
  for _, points in ipairs(scores) do
    local level = scoreLevel(points, target)
    if not levelSeen[level] then
      levels[#levels + 1] = level
      levelSeen[level] = true
    end
  end
  table.sort(levels, function(a, b) return a > b end)
  local placeByLevel, result = {}, {}
  for place, level in ipairs(levels) do placeByLevel[level] = place end
  for i, points in ipairs(scores) do result[i] = placeByLevel[scoreLevel(points, target)] end
  return result
end

return Finish
