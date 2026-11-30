program TestChallengeGroups;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, UChallengeGroups, UPartyRoundResults;

procedure Check(Condition: boolean; const Failure: string);
begin
  if not Condition then raise Exception.Create(Failure);
end;

procedure CheckBalancedSchedule(Groups: TChallengeGroups; EntrantCount, Target, Cycles: integer);
var
  Heat: TChallengeHeat;
  Seen: set of byte;
  Cycle, Number, Entrant, MinSize, MaxSize, Size: integer;
  Scores: array of integer;
begin
  Check(Groups.Configure(EntrantCount, Target, Cycles), 'Configure balanced schedule');
  Check(Groups.CycleCount = Cycles, 'Configured cycles');
  Check(Groups.HeatCount = Cycles * Groups.HeatsPerCycle, 'Scheduled heat total');
  for Cycle := 1 to Cycles do
  begin
    Seen := [];
    MinSize := Target + 1;
    MaxSize := 0;
    for Number := 1 to Groups.HeatsPerCycle do
    begin
      Check(Groups.CurrentHeat(Heat), 'Scheduled heat exists');
      Check(Heat.Cycle = Cycle, 'Heat cycle is one-based');
      Check(Heat.Id = (Cycle - 1) * Groups.HeatsPerCycle + Number, 'Stable sequential heat ID');
      Size := Length(Heat.Entrants);
      Check((Size >= 2) and (Size <= Target), 'Avoid singleton heats and respect capacity');
      if Size < MinSize then MinSize := Size;
      if Size > MaxSize then MaxSize := Size;
      for Entrant in Heat.Entrants do
      begin
        Check((Entrant >= 0) and (Entrant < EntrantCount), 'Entrant index stays within roster');
        Check(not (Entrant in Seen), 'Entrant cannot appear twice in one cycle');
        Include(Seen, Entrant);
      end;
      SetLength(Scores, Size);
      Check(Groups.RecordHeat(Heat.Id, Scores, true), 'Record completed heat');
    end;
    Check(MaxSize - MinSize <= 1, 'Uneven heats differ by only one singer');
    for Entrant := 0 to EntrantCount - 1 do
      Check(Entrant in Seen, 'Every entrant appears once per cycle');
  end;
  Check(Groups.Finished and not Groups.CurrentHeat(Heat), 'Final heat ends the stage');
end;

procedure CheckScoring(Groups: TChallengeGroups);
var
  Heat, Retry: TChallengeHeat;
  Rows: TChallengeStandings;
begin
  Check(Groups.Configure(5, 5, 1), 'Configure five-way heat');
  Check(Groups.CurrentHeat(Heat), 'Read current heat');
  Check(not Groups.RecordHeat(Heat.Id, [900, 900, 850, 800, 800], false), 'Abort or skip does not score');
  Check(not Groups.RecordHeat(Heat.Id, [900, 900], true), 'Reject truncated results');
  Check(not Groups.RecordHeat(Heat.Id, [900, 900, 850, 800, -1], true), 'Reject invalid results');
  Rows := Groups.Standings;
  Check(Rows[0].Played = 0, 'Rejected results cannot partially commit');
  Check(Groups.LastResult.Outcome = proPending, 'An abort leaves the heat open for retry');
  Check(not Groups.Configure(2, 3, 1), 'Two players use the existing knockout');
  Check(not Groups.Configure(5, 25, 1), 'Unsupported input count is rejected');
  Check(not Groups.Configure(5, 5, 0), 'At least one cycle is required');
  Check(Groups.CurrentHeat(Retry) and (Retry.Id = Heat.Id) and
    (Retry.Entrants[0] = Heat.Entrants[0]), 'Retries reuse the same heat');
  Check(Groups.RecordHeat(Heat.Id, [900, 900, 850, 800, 800], true), 'Accept a finished tied heat');
  Check(not Groups.RecordHeat(Heat.Id, [900, 900, 850, 800, 800], true), 'Reject duplicate finish');
  Check((Groups.LastResult.Id = Heat.Id) and
    (Groups.LastResult.RawScores[2] = 850) and (Groups.LastResult.Points[2] = 1),
    'The committed result retains singer scores independently of standings points');
  Rows := Groups.Standings;
  Check((Rows[0].Points = 3) and (Rows[0].Rank = 1) and
    (Rows[1].Points = 3) and (Rows[1].Rank = 1), 'Tied first receives three points each');
  Check((Rows[2].Points = 1) and (Rows[2].Rank = 3), 'Competition rank skips second');
  Check((Rows[3].Points = 0) and (Rows[4].Points = 0) and
    (Rows[3].Rank = 4) and (Rows[4].Rank = 4), 'Fourth and below receive zero');
  Check(Groups.Configure(4, 4, 1), 'Reconfigure and reset points');
  Check(Groups.CurrentHeat(Heat) and Groups.RecordHeat(Heat.Id, [100, 200, 200, 300], true),
    'Accept tied second in arbitrary score order');
  Rows := Groups.Standings;
  Check((Rows[0].Entrant = 3) and (Rows[0].Points = 3) and
    (Rows[1].Entrant = 1) and (Rows[1].Points = 1) and (Rows[2].Rank = 2) and
    (Rows[3].Entrant = 0) and (Rows[3].Rank = 4), 'Stable standings by seed break display order only');
end;

var
  Groups: TChallengeGroups;
  Count, Target: integer;
begin
  Groups := TChallengeGroups.Create;
  try
    for Count := ChallengeMinHeatSize to ChallengeMaxEntrants do
      for Target := ChallengeMinHeatSize to ChallengeMaxHeatSize do
        CheckBalancedSchedule(Groups, Count, Target, 3);
    CheckScoring(Groups);
    WriteLn('Challenge groups passed');
  finally
    Groups.Free;
  end;
end.
