local pass = {}
pass.warningSeconds = 1.75

function pass.phraseStarts(chart)
  local starts, used = {}, {}
  for _, line in ipairs(chart or {}) do
    if line.Scored and line.End > line.Start and line.EndSeconds > line.StartSeconds then
      local first
      for _, note in ipairs(line.Notes or {}) do
        if note.NoteType >= 1 and note.NoteType <= 4 and note.Length > 0 and
           (not first or note.Start < first) then first = note.Start end
      end
      if first then
        local time = line.StartSeconds + (first - line.Start) *
          ((line.EndSeconds - line.StartSeconds) / (line.End - line.Start))
        if not used[time] then
          starts[#starts + 1], used[time] = time, true
        end
      end
    end
  end
  table.sort(starts)
  return starts
end

function pass.singer(names, phrase)
  return names[(math.max(1, phrase) - 1) % #names + 1]
end

function pass.at(starts, time)
  local low, high = 1, #starts
  while low <= high do
    local middle = math.floor((low + high) / 2)
    if starts[middle] <= time then low = middle + 1 else high = middle - 1 end
  end
  local nextTime = starts[high + 1]
  local warning = high >= 1 and nextTime ~= nil and time >= nextTime - pass.warningSeconds
  return math.max(1, high), warning, warning and nextTime or nil
end

return pass
