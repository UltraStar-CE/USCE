program TestPartyConfiguredRules;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses Math, SysUtils, UPartyConfiguredRules, UPartyOptions, UPartyRoundResults, UPartyRace;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

procedure CheckDistribution(Minimum, Bins, FullCount: integer);
var I, Target: integer; Counts: array[1..10] of integer;
begin
  FillChar(Counts, SizeOf(Counts), 0);
  for I := 0 to Bins - 1 do
  begin
    Target := DrawConfiguredTarget(Minimum, PartyRaceFull, (I + 0.5) / Bins);
    Inc(Counts[Target div 1000]);
  end;
  Check(Counts[10] = FullCount, 'Full-song probability');
  for I := 1 to 9 do
    if I < Minimum div 1000 then Check(Counts[I] = 0, 'Lower targets excluded')
    else Check(Counts[I] = 10, 'Eligible shorter targets uniformly distributed');
end;

procedure CheckRoundOptions;
var
  Schema: TPartyModeOptions;
  Settings: TPartyOptionValues;
  Plan: TConfiguredPartyPlan;
  I: integer;
begin
  Schema := ConfiguredPartyOptions(cpkRandom, 4, true, true);
  Check(PartyOptionsValid(Schema), 'Native configuration schema');
  for I := 0 to High(Schema) do
    if Schema[I].Key = 'choir' then
      Check((Length(Schema[I].Values) = 2) and (PartyOptionIndex(Schema[I], 2) >= 0),
        'Choir exposes only Off and the existing scored value');
  Settings := ResolvePartyOptions(Schema, nil);
  Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
  Check(not Plan.TimedMute and (Plan.BlindLead = 0), 'New modifiers default to off');
  for I := 0 to High(Schema) do
    if Schema[I].Key = 'blind_lead' then Settings[I] := 500
    else if Schema[I].Key = 'mute_music' then Settings[I] := PartyMuteIntervals
    else if Schema[I].Key = 'cues' then Settings[I] := 1
    else if (Schema[I].Key = 'min_target') or (Schema[I].Key = 'max_target') then Settings[I] := 5000;
  Settings := ResolvePartyOptions(Schema, Settings);
  Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
  Check(Plan.TimedMute and (Plan.Effects[ceMuteMusic] = 0) and (Plan.BlindLead = 500) and
    (Plan.Cues = 1) and (Plan.Target = 5000) and not Plan.ShortSong, 'Race with lead, hidden lyrics and timed mutes');
  for I := 0 to High(Schema) do
    if Schema[I].Key = 'cues' then Settings[I] := 2;
  Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
  Check(Plan.BlindLead = 0, 'A falling lead cannot reveal permanently hidden notes');
  DrawCompatibleSingingOptions(Schema, Settings, 1, false, 1, true);
  for I := 0 to High(Schema) do
    if Schema[I].Key = 'blind_lead' then Check(Settings[I] = 0, 'No lead in a solo round');
  Settings := ResolvePartyOptions(Schema, nil);
  for I := 0 to High(Schema) do
    if (Schema[I].Key = 'hold_the_line') or (Schema[I].Key = 'perfect_lines') or
       (Schema[I].Key = 'handicap') or (Schema[I].Key = 'short_song') then Settings[I] := 1
    else if Schema[I].Key = 'hide_lyrics' then Settings[I] := 100;
  Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
  Check((Plan.Survival <> csNone) and Plan.Handicap and Plan.ShortSong and
    (Plan.Voices = 1) and (Plan.Target = PartyRaceFull) and
    (Plan.Effects[ceHideLyrics] = 10) and (Plan.Effects[ceMuteMusic] = 0),
    'Native independent options and survival-forced full target');
  for I := 0 to High(Schema) do
    if Schema[I].Key = 'hide_lyrics_coverage' then Settings[I] := 35;
  Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
  Check(Plan.Effects[ceHideLyrics] = 35, 'Always selected, independently configured coverage');
  Check(ConfiguredPartyBlockReason(Plan) = '', 'Single-voice survival can combine with Handicap and Short Song');
  Plan.Handicap := false;
  Check(not Plan.CanShareLines, 'Survival keeps one scoring lane per team');
  Plan.Survival := csNone;
  Plan.Handicap := true;
  Check(not Plan.CanShareLines, 'Handicap keeps its own team scoring');
  Plan.Handicap := false;
  Check(Plan.CanShareLines, 'Shared lines can add singers to a one-voice round');
  Plan.PassMic := true;
  Check(not Plan.CanShareLines, 'Handoff keeps one singer per lane');
  Plan.PassMic := false;
  Plan.Voices := 2;
  Check(not Plan.CanShareLines, 'Multipart charts retain their assigned voices');
  Plan.Survival := csHold;
  Check(ConfiguredPartyBlockReason(Plan) = 'PARTY_DUET_SURVIVAL_INCOMPATIBLE', 'Block multi-voice survival');
  Plan.Voices := 1;
  Plan.Medley := 1;
  Plan.Survival := csPerfect;
  Check(ConfiguredPartyBlockReason(Plan) = 'PARTY_MEDLEY_RULE_INCOMPATIBLE', 'Block Perfect Lines in a medley');
  Plan.Survival := csNone;
  Plan.Handicap := false;
  Plan.ShortSong := false;
  Check(ConfiguredPartyBlockReason(Plan) = '', 'Allow a regular one-voice medley');
  Plan := DrawConfiguredPartyPlan(cpkHandicap, nil, nil);
  Check((Plan.Target = PartyRaceFull) and Plan.Handicap, 'Handicap preset defaults');
end;

procedure CheckEffects;
var
  Phrases, Hidden: TConfiguredPhrases;
  Timeline: TConfiguredEffectTimeline;
  I: integer;
  Selected: set of byte;
begin
  SetLength(Phrases, 100);
  for I := 0 to High(Phrases) do
  begin
    Phrases[I].Line := I;
    Phrases[I].StartBeat := 10;
    Phrases[I].EndBeat := 20;
  end;
  Timeline.Select(ceHideLyrics, 100, Phrases);
  Timeline.Select(ceMuteMusic, 50, Phrases);
  Timeline.Select(ceHideNotes, 0, Phrases);
  Hidden := Timeline.HiddenLyrics;
  Check(Length(Hidden) = 100, '100% coverage affects every phrase');
  Timeline.Select(ceHideLyrics, 50, Phrases);
  Hidden := Timeline.HiddenLyrics;
  Check(Length(Hidden) = 50, '50% coverage affects half the phrases');
  Selected := [];
  for I := 0 to High(Hidden) do
  begin
    Check(not (Hidden[I].Line in Selected), 'Sample without replacement');
    Include(Selected, Hidden[I].Line);
  end;
  Check((Timeline.AtBeat(9.9) = []) and
    (Timeline.AtBeat(10) = [ceHideLyrics, ceMuteMusic]) and
    (Timeline.AtBeat(19.99) = [ceHideLyrics, ceMuteMusic]) and
    (Timeline.AtBeat(20) = []), 'Independent effects combine over half-open phrases and restore');
end;

procedure CheckCompatibleRoundDraws;
var
  Schema: TPartyModeOptions;
  Settings: TPartyOptionValues;
  Plan: TConfiguredPartyPlan;
  I: integer;
  Medleys: set of 1..2;
begin
  Schema := ConfiguredPartyOptions(cpkRandom, 4, true, true);
  Settings := ResolvePartyOptions(Schema, nil);
  for I := 0 to High(Schema) do
    if Schema[I].Key = 'pass_medley' then Settings[I] := 3;
  Medleys := [];
  for I := 1 to 50 do
  begin
    Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
    Check(Plan.PassMic and (Plan.Medley in [1, 2]), 'Draw exactly one enabled medley length');
    Include(Medleys, Plan.Medley);
  end;
  Check(Medleys = [1, 2], 'Either medley length may be drawn');

  for I := 0 to High(Schema) do
    if Schema[I].Key = 'team_voices' then Settings[I] := 2
    else if Schema[I].Key = 'choir' then Settings[I] := 2
    else if (Schema[I].Key = 'handicap') or (Schema[I].Key = 'pass_mic') or
            (Schema[I].Key = 'shared_lines') then Settings[I] := 1;
  DrawCompatibleSingingOptions(Schema, Settings, 1, false, 1, true);
  Plan := DrawConfiguredPartyPlan(cpkRandom, Schema, Settings);
  Check((Plan.Voices = 1) and not Plan.Choir and (Plan.Medley = 0) and
    not Plan.PassMic and not Plan.Handicap and not Plan.Shared,
    'Keep compatible rules for a round with one singer and no teammates');
end;

procedure CheckSurvival;
var
  State: TConfiguredSurvivalState;
  Ranking: AParty_TeamRanking;
  Race: TPartyRace;
  Scores: TPartyRaceScores;
begin
  State.Start(4);
  State.Eliminate([true, true, false, false], [400, 500, 600, 700]);
  State.Eliminate([true, false, true, false], [900, 1000, 1100, 1200]);
  Ranking := State.Ranking([9999, 8888, 7777, 1200]);
  Check((State.Active = 1) and (State.Frozen[0] = 400) and
    (Ranking[0].Rank = 3) and (Ranking[1].Rank = 3) and
    (Ranking[2].Rank = 2) and (Ranking[3].Rank = 1),
    'Simultaneous eliminations tie and eliminated scores stay frozen');
  Check(SameValue(ConfiguredHoldThreshold(40, 10, 90), 0.5) and
    (ConfiguredHoldThreshold(70, 10, 90) = 1), 'Hold threshold rises to full at three quarters');
  Check(not ConfiguredPastHalfway(39.99, 10, 70) and
    ConfiguredPastHalfway(40, 10, 70), 'Short song stops at the first midpoint phrase boundary');
  Race.Points := TPartyRaceScores.Create(5000, 4000, 3000);
  QueueRaceCheckpoint(Race, 50, TPartyRaceScores.Create(100, 100, 100));
  Scores := ApplyRaceCheckpoint(Race, 1, [1, 0, 0]);
  Check((Scores[0] = 600) and (Scores[1] = 490) and (Scores[2] = 400),
    'Survival handicap chooses the leader from remaining teams');
end;

begin
  RandSeed := 494;
  CheckDistribution(0, 180, 90);
  CheckDistribution(5000, 200, 150);
  Check(DrawConfiguredTarget(10000, 10000, 0.99) = 10000, 'Full-to-Full always plays through');
  Check(DrawConfiguredTarget(5000, 5000, 0.99) = 5000, 'Equal endpoints always select the same target');
  CheckRoundOptions;
  CheckCompatibleRoundDraws;
  CheckEffects;
  CheckSurvival;
  WriteLn('Native configurable Party rules passed');
end.
