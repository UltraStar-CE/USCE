program phone_timing_test;
{$MODE Delphi}{$H+}{$ASSERTIONS ON}
uses UPhoneTiming;

var Fit: TPhoneTiming;
    I, J, T, Lag, Expected, LastWait: integer;

procedure BeginTake(Limit: integer);
var L, N, A: integer;
begin
  Fit.Start('owner', 140, Limit);
  for L := 0 to 4 do
    for N := 0 to 6 do
    begin
      A := 500 + L * 1800 + N * 180;
      Fit.AddNote(A, A + 180, (N * 5 + L * 3) mod 12, L);
    end;
end;

begin
  BeginTake(160);
  Fit.RememberBeat(123456, 1, 0, 4096, 8, 1, 5, true);
  Assert(Fit.Pending = 0);
  Fit.Epoch := 1;
  for I := 1 to 12 do Fit.RememberBeat(I * 60000, I, 0, 4096, 8, 1, 5, true);
  Assert((Fit.Pending = 8) and Fit.Opening[0].Golden);
  BeginTake(20);
  Fit.Epoch := 2;
  Fit.RememberBeat(123456, 1, 0, 4096, 8, 1, 5, true);
  Assert(Fit.Pending = 0);
  for I := -1 to 1 do
  begin
    BeginTake(160);
    Lag := I * 100;
    LastWait := 500;
    for T := 0 to 250 do
    begin
      J := T * 40 - 500 - Lag;
      if (J < 0) or (J mod 1800 >= 1260) then Expected := -1
      else Expected := ((J mod 1800 div 180) * 5 + (J div 1800) * 3) mod 12;
      Fit.Observe(T * 40, Expected);
      Fit.Observe(T * 40, 4); // duplicate
      Assert(Abs(Fit.ShiftMs) <= 160);
      Assert(Fit.WaitMs <= LastWait);
      LastWait := Fit.WaitMs;
      if Fit.Phrases >= 2 then Assert(Abs(Fit.ShiftMs - Lag) <= 30);
    end;
    Assert((Fit.Phrases = 5) and (Fit.WaitMs = 20));
  end;
  BeginTake(20);
  for T := 0 to 250 do
  begin
    J := T * 40 - 600;
    if (J < 0) or (J mod 1800 >= 1260) then Expected := -1
    else Expected := ((J mod 1800 div 180) * 5 + (J div 1800) * 3) mod 12;
    Fit.Observe(T * 40, Expected);
    if Fit.Phrases < 2 then Assert(Fit.ShiftMs = 0);
    Assert((Fit.BaseMs = 140) and (Abs(Fit.ShiftMs) <= 20));
  end;
  BeginTake(80);
  for T := 0 to 250 do Fit.Observe(T * 40, 9);
  Assert((Fit.Phrases = 0) and (Fit.ShiftMs = 0) and (Fit.WaitMs = 80));
  Fit.Start('replacement', 165, 40);
  for T := 0 to 250 do Fit.Observe(T * 40, -1);
  Assert((Fit.Phrases = 0) and (Fit.BaseMs = 165) and (Fit.WaitMs = 0) and not Fit.Ready);
  WriteLn('Phone timing checks passed');
end.
