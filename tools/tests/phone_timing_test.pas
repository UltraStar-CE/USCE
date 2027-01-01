program phone_timing_test;
{$MODE Delphi}{$H+}{$ASSERTIONS ON}
uses UPhoneTiming;

var Fit: TPhoneTiming;
    I, J, T, Lag, Expected, LastWait, Estimate, Previous: integer;

procedure BeginTake(Limit: integer; Remembered: boolean = false);
var L, N, A: integer;
begin
  Fit.Start('owner', 140, Limit, Remembered);
  for L := 0 to 4 do
    for N := 0 to 6 do
    begin
      A := 500 + L * 1800 + N * 180;
      Fit.AddNote(A, A + 180, (N * 5 + L * 3) mod 12, L);
    end;
end;

procedure TestDelayedProbes;
const
  Origin = 10000000;
  Deadline = 2000000;
var
  Sent: array[0..127] of int64;
  Frame, Request, Center: int64;
  Tick, K, Slot, TimeMs, Offset, Pitch: integer;
begin
  BeginTake(160);
  Fit.Epoch := 1;
  FillChar(Sent, SizeOf(Sent), 0);
  for Tick := 0 to 550 do
  begin
    Frame := Origin + Tick * ProbeStepUs;
    Request := Fit.PlanProbes(Frame, Origin, Deadline);
    for K := 0 to 5 do
    begin
      Slot := (Request div ProbeStepUs) mod Length(Sent);
      if (Sent[Slot] = 0) or (Frame - Sent[Slot] > Deadline) then Sent[Slot] := Frame;
      Inc(Request, ProbeStepUs);
    end;
    Center := Fit.NextProbeUs;
    Slot := (Center div ProbeStepUs) mod Length(Sent);
    if Frame - Sent[Slot] < 500000 then Continue;
    Assert((Sent[Slot] <> 0) and (Frame - Center < Deadline));
    TimeMs := (Center - Origin) div 1000 - Fit.BaseMs;
    Offset := TimeMs - 500 - 100;
    if (Offset < 0) or (Offset mod 1800 >= 1260) then Pitch := -1
    else Pitch := ((Offset mod 1800 div 180) * 5 + (Offset div 1800) * 3) mod 12;
    Fit.Observe(TimeMs, Pitch);
    Inc(Fit.NextProbeUs, ProbeStepUs);
  end;
  Assert((Fit.Phrases = 5) and (Abs(Fit.ShiftMs - 100) <= 30));
  Frame := Frame + 2 * Deadline;
  Request := Fit.PlanProbes(Frame, Origin, Deadline);
  Assert((Request = Fit.NextProbeUs) and (Frame - Request < 200000));
end;

begin
  TestDelayedProbes;
  BeginTake(160);
  Fit.RememberBeat(123456, 1, 0, 4096, 8, 1, 5, true);
  Assert(Fit.Pending = 0);
  Fit.Epoch := 1;
  for I := 1 to 80 do Fit.RememberBeat(I * 60000, I, 0, 4096, 8, 1, 5, true);
  Assert((Fit.Pending = Length(Fit.Opening)) and (Fit.Pending >= 33) and Fit.Opening[0].Golden);
  BeginTake(20);
  Fit.Epoch := 2;
  Fit.RememberBeat(123456, 1, 0, 4096, 8, 1, 5, true);
  Assert(Fit.Pending = 0);
  for I := -1 to 1 do
  begin
    BeginTake(160);
    Lag := I * 100;
    Fit.Epoch := 1;
    LastWait := 500;
    for T := 0 to 250 do
    begin
      J := T * 40 - 500 - Lag;
      if (J < 0) or (J mod 1800 >= 1260) then Expected := -1
      else Expected := ((J mod 1800 div 180) * 5 + (J div 1800) * 3) mod 12;
      Fit.Observe(T * 40, Expected);
      Fit.Observe(T * 40, 4); // duplicate
      if Fit.Phrases < 3 then Assert(not Fit.StableEstimate(Estimate));
      Assert(Abs(Fit.ShiftMs) <= 160);
      Assert(Fit.WaitMs <= LastWait);
      LastWait := Fit.WaitMs;
      if Fit.Phrases >= 2 then Assert(Abs(Fit.ShiftMs - Lag) <= 30);
    end;
    Assert((Fit.Phrases = 5) and (Fit.WaitMs = 20));
    Assert(Fit.StableEstimate(Estimate) and (Abs(Estimate - 140 - Lag) <= 30));
  end;
  // Two clean lines, then silence, a sustained pitch and wrong notes.
  BeginTake(160);
  Fit.Epoch := 1;
  for T := 0 to 250 do
  begin
    J := T * 40 - 600;
    if (J < 0) or (J mod 1800 >= 1260) then Expected := -1
    else case J div 1800 of
      0,1: Expected := ((J mod 1800 div 180) * 5 + (J div 1800) * 3) mod 12;
      2: Expected := -1;
      3: Expected := 7;
      else Expected := (T * 7) mod 12;
    end;
    Fit.Observe(T * 40, Expected);
    Assert(not Fit.StableEstimate(Estimate));
  end;
  Assert(Abs(Fit.ShiftMs - 100) <= 30);
  Assert(Fit.Phrases = 2);
  BeginTake(160, true);
  Previous := 0;
  for T := 0 to 250 do
  begin
    // Alternate early and late singing around the remembered baseline.
    Lag := 120;
    if Odd(T * 40 div 1800) then Lag := -120;
    J := T * 40 - 500 - Lag;
    if (J < 0) or (J mod 1800 >= 1260) then Expected := -1
    else Expected := ((J mod 1800 div 180) * 5 + (J div 1800) * 3) mod 12;
    Fit.Observe(T * 40, Expected);
    Assert(Abs(Fit.ShiftMs - Previous) <= 10);
    Assert(not Fit.StableEstimate(Estimate));
    Previous := Fit.ShiftMs;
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
  Assert((Fit.Phrases = 0) and (Fit.ShiftMs = 0) and (Fit.WaitMs = 0));
  Fit.Start('replacement', 165, 40);
  for T := 0 to 250 do Fit.Observe(T * 40, -1);
  Assert((Fit.Phrases = 0) and (Fit.BaseMs = 165) and (Fit.WaitMs = 0) and not Fit.Ready);
  WriteLn('Phone timing checks passed');
end.
