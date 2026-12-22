{ Integration test. In a disposable configured build, include this procedure
  before Main in UMain, add UPartyRoundResults and UPartyConfiguredRules
  to its uses and call TestBoardDraw after Party.RegisterStockPresets. }
procedure TestBoardDraw;
var
  Tied: TPartyRoundResult;
  Plan: TConfiguredPartyPlan;
  I, Tile: integer;

  procedure Check(OK: boolean; const Reason: string);
  begin
    if OK then Exit;
    Writeln('FAIL: ', Reason);
    Halt(1);
  end;

begin
  Party.SelectFormat(pfTicTacToe);
  Party.AddTeam('Blue');
  Party.AddTeam('Red');
  Party.AddPlayer(0, 'A');
  Party.AddPlayer(1, 'B');
  Check(not Party.BoardOption('guess_song'), 'quiz');
  Check(not Party.BoardOption('audience_choice'), 'audience');
  Check(not Party.BoardOption('rapid_tap'), 'rapid tap');
  Check(Party.BoardOption('personal_performance'), 'performance');
  Check(Party.StartTicTacToe, 'start');
  for I := 0 to 17 do
  begin
    Tile := I mod 9;
    Check(Party.SelectTicTacToeTile(Tile), 'select');
    Check(Party.Modes[Party.Rounds[I].Mode].Name = Party_Formation_Mode, 'singing only');
    if I < 9 then Plan := Party.Rounds[I].ConfiguredPlan
    else
    begin
      Plan := Party.Rounds[Tile].ConfiguredPlan;
      Check(CompareMem(@Plan, @Party.Rounds[I].ConfiguredPlan, SizeOf(Plan)), 'changed draw');
    end;
    Check(Plan.Voices > 0, 'missing draw');
    Tied.Id := I;
    Tied.Kind := prkSinging;
    Tied.Outcome := proCompleted;
    SetLength(Tied.Ranking, 2);
    Tied.Ranking[0].Team := 0;
    Tied.Ranking[1].Team := 1;
    Tied.Ranking[0].Rank := 1;
    Tied.Ranking[1].Rank := 1;
    Check(Party.TicTacToe.TryApplyRound(Tied), 'tie');
    Party.Rounds[I].AlreadyPlayed := true;
  end;
  Writeln('PASS: all nine tiles sing and retain their draw on retry');
  Halt(0);
end;
