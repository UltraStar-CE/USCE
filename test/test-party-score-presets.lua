-- Each stock preset uses the same native race, while preserving its public mode ID.
for _, target in ipairs({2000, 5000, 7000}) do
  for _, blind in ipairs({false, true}) do
    local suffix = blind and "pointsblind" or "points"
    local stem = target .. suffix
    local registration
    register = function(name) assert(name == "party mode: " .. stem) end
    require = function(name) assert(name == "Usdx.Party") end
    Party = {
        Register = function(mode) registration = mode end,
    }
    dofile("game/plugins/" .. stem .. ".usdx")
    assert(plugin_init())
    assert(registration.Name == target .. (blind and "PointsBlind" or "points"))
    assert(registration.CanParty and registration.CanNonParty)
    local rules = registration.SingingRules
    assert(rules.target == target and rules.ranking == "threshold")
    assert((rules.hideNotes or false) == blind)
  end
end
print("Six stock score-race presets use the native rules")

for _, preset in ipairs({
  {"blindLyrics", "BlindLyrics", true, false},
  {"blindNotes", "Blind", false, true},
  {"blindLyricsAndNotes", "BlindTotal", true, true},
}) do
  register = function() end
  Party.Register = function(mode)
    assert(mode.Name == preset[2])
    assert((mode.SingingRules.hideLyrics or false) == preset[3])
    assert((mode.SingingRules.hideNotes or false) == preset[4])
  end
  dofile("game/plugins/" .. preset[1] .. ".usdx")
  assert(plugin_init())
end
