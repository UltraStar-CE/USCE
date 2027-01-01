{ Temporary microphone alignment. Only chart time and detected pitch enter
  the fit. Neither the saved calibration nor previously scored beats change. }
unit UPhoneTiming;

{$IFDEF FPC}{$MODE Delphi}{$H+}{$ENDIF}
interface
const
  TimingStep = 10;
  ProbeStepUs = 20000;
  RecoveryBeatSlots = 256;
  OpeningBeatSlots = 64;
  // Observe beyond the correction limit. A maximum on the boundary of
  // a narrow search is not evidence that the true delay is there.
  TimingBins = 32;
type
  TTimingCurve = array[-TimingBins..TimingBins] of double;
  TTimingNote = record
    FirstMs, LastMs: int64;
    Tone, Line: integer;
  end;
  TOpeningBeat = record
    CenterUs: int64;
    Beat, Line, Count, Target, Tolerance: integer;
    Points: double;
    Golden, Reviewed: boolean;
  end;
  TPhoneTiming = record
  private
    Evidence, Phrase: TTimingCurve;
    First, Used, Samples, PreviousSign, LastPitch, Changes, PhraseStart: integer;
    Agreed, LastEstimate: integer;
    Anchored: boolean;
    LastTime: int64;
    procedure FinishPhrase;
    procedure TryFirstFit;
  public
    // At 30 ms per beat the provisional first second can span 33 beats.
    Opening: array[0..OpeningBeatSlots-1] of TOpeningBeat;
    Pending, ReviewedBeats: integer;
    Notes: array of TTimingNote;
    Owner: UTF8String;
    Epoch: LongWord;
    BaseMs, LimitMs, ShiftMs, WaitMs, Phrases, Confidence: integer;
    NextProbeUs, LastGoodUs: int64;
    procedure Start(const Id: UTF8String; Baseline, Limit: integer; Remembered: boolean = false);
    procedure AddNote(A, B: int64; Pitch, Line: integer);
    procedure Observe(TimeMs: int64; Pitch: integer);
    procedure RememberBeat(CenterUs: int64; Beat, Line, Count, Target, Tolerance: integer;
      Points: double; Golden: boolean);
    function PlanProbes(FrameUs, OriginUs, WaitUs: int64): int64;
    function NeedsPitch(TimeMs: int64): boolean;
    function Ready: boolean;
    function StableEstimate(out DelayMs: integer): boolean;
  end;

implementation
uses Math;

procedure TPhoneTiming.RememberBeat(CenterUs: int64; Beat, Line, Count, Target, Tolerance: integer;
  Points: double; Golden: boolean);
var B: ^TOpeningBeat;
begin
  if not Ready or Anchored or (LimitMs <> 160) or (Phrases <> 0) or (Confidence <> 0) or
     (Pending >= Length(Opening)) or ((Pending > 0) and (Opening[0].Line <> Line)) then Exit;
  B := @Opening[Pending];
  B^.CenterUs := CenterUs;
  B^.Beat := Beat;
  B^.Line := Line;
  B^.Count := Count;
  B^.Target := Target;
  B^.Tolerance := Tolerance;
  B^.Points := Points;
  B^.Golden := Golden;
  B^.Reviewed := false;
  Inc(Pending);
end;

procedure TPhoneTiming.Start(const Id: UTF8String; Baseline, Limit: integer; Remembered: boolean);
begin
  Self := Default(TPhoneTiming);
  Owner := Id;
  BaseMs := Baseline;
  LimitMs := EnsureRange(Limit, 0, 160);
  Anchored := Remembered or (LimitMs < 160);
  WaitMs := 0;
  LastPitch := -1;
  LastTime := Low(int64);
end;

function TPhoneTiming.Ready: boolean;
begin
  Result := (Owner <> '') and (Epoch <> 0);
end;

procedure TPhoneTiming.AddNote(A, B: int64; Pitch, Line: integer);
begin
  if (B <= A) or ((Used > 0) and (A < Notes[Used-1].FirstMs)) then Exit;
  if Used = Length(Notes) then SetLength(Notes, Used * 2 + 64);
  Notes[Used].FirstMs := A;
  Notes[Used].LastMs := B;
  Notes[Used].Tone := ((Pitch mod 12) + 12) mod 12;
  Notes[Used].Line := Line;
  if Used = 0 then
    if not Anchored then WaitMs := 500 else WaitMs := 0;
  Inc(Used);
end;

procedure TPhoneTiming.TryFirstFit;
var Trial: TPhoneTiming;
begin
  // Only for the generic prior. Score pending beats at one provisional
  // offset, never select a best pitch per beat. Do not count this phrase
  // twice when it ends or build on an ambiguous partial observation.
  if Anchored or (Phrases > 0) or (Confidence <> 0) or
     (Samples < 12) or (Samples mod 4 <> 0) or (Changes < 2) then Exit;
  Trial := Self;
  Trial.FinishPhrase;
  if (Trial.Confidence < 85) or (Trial.Agreed = 0) or (Abs(Trial.ShiftMs) >= LimitMs) then Exit;
  ShiftMs := Trial.ShiftMs;
  Anchored := true;
  Confidence := Trial.Confidence;
  WaitMs := LimitMs;
end;

function TPhoneTiming.StableEstimate(out DelayMs: integer): boolean;
begin
  DelayMs := BaseMs + ShiftMs;
  Result := Ready and (LimitMs = 160) and (Agreed >= 3) and
    (Abs(ShiftMs) < LimitMs) and (Confidence >= 85);
end;

procedure TPhoneTiming.FinishPhrase;
var
  I, Best, Direction, Goal, Radius, Transitions: integer;
  Peak, FloorFit, Mass, Near, Total, Delta, Sigma: double;
  Weights: TTimingCurve;
begin
  if Phrases = 0 then
  begin
    // Give up the initial hold even for silence or a sustained note.
    WaitMs := Min(WaitMs, LimitMs);
  end;
  // A held tone, a silent line or a poor melody match cannot identify a lag.
  Transitions := 0;
  I := PhraseStart + 1;
  while (I < Used) and (Notes[I].Line = Notes[PhraseStart].Line) and
    (Notes[I].FirstMs <= LastTime) and (Transitions < 2) do
  begin
    if Notes[I].Tone <> Notes[I-1].Tone then Inc(Transitions);
    Inc(I);
  end;
  if (Samples >= 10) and (Changes >= 2) and (Transitions >= 2) then
  begin
    Peak := MaxValue(Phrase) / Samples;
    FloorFit := MinValue(Phrase) / Samples;
    if (Peak >= 0.40) and (Peak - FloorFit >= 0.12) then
    begin
      Inc(Phrases);
      Best := 0;
      Sigma := Max(6.0, LimitMs / TimingStep);
      for I := -TimingBins to TimingBins do
      begin
        // Cap influence per phrase, retain competing lags and allow recovery.
        Evidence[I] := Evidence[I] * 0.90 +
          Max(-6.0, (Phrase[I]/Samples - Peak) * Min(30, Samples));
        Weights[I] := Evidence[I] - 0.5 * Sqr(I / Sigma);
      end;
      for I := -TimingBins to TimingBins do
        if Weights[I] > Weights[Best] then Best := I;
      Mass := 0;
      Total := 0;
      Near := 0;
      for I := -TimingBins to TimingBins do
      begin
        Delta := Exp(Weights[I] - Weights[Best]);
        Mass := Mass + Delta;
        Total := Total + Delta * I;
        if Abs(I - Best) <= 6 then Near := Near + Delta;
      end;
      Confidence := Round(100 * Near / Mass);
      Goal := Round(Total / Mass) * TimingStep;
      Direction := Sign(Goal);
      if (Confidence < 65) or (Abs(Goal) < 20) then Direction := 0;
      if LimitMs <= 40 then
      begin
        // Two independent phrases must each show a substantial gain
        // over the measured baseline. Never move on an inconclusive line.
        if (Abs(Goal) < 80) or (Phrase[Best] - Phrase[0] < 0.15 * Samples) then Direction := 0;
        if (Direction <> 0) and (Direction = PreviousSign) then
          ShiftMs := EnsureRange(ShiftMs + Direction * TimingStep, -LimitMs, LimitMs);
      end
      else if (Confidence >= 80) and (Peak >= 0.55) and
              (Phrase[Best] >= (Peak - 0.10) * Samples) then
      begin
        // Acquire once. After that, one timing bin per reliable phrase
        // and a two-bin deadband prevent corrections from chasing vibrato.
        if not Anchored then
          ShiftMs := EnsureRange(Goal, -LimitMs, LimitMs)
        else if Abs(Goal - ShiftMs) >= 2 * TimingStep then
          ShiftMs := EnsureRange(ShiftMs + Sign(Goal - ShiftMs) * TimingStep, -LimitMs, LimitMs);
        Anchored := true;
      end;
      // Confidence includes earlier lines. Require this line to support
      // the estimate independently before remembering it for another song.
      if (Confidence >= 85) and (Peak >= 0.65) and
         (Phrase[ShiftMs div TimingStep] >= (Peak - 0.08) * Samples) then
      begin
        if Abs(ShiftMs - LastEstimate) > 40 then Agreed := 0;
        Inc(Agreed);
        LastEstimate := ShiftMs;
      end
      else Agreed := 0;
      PreviousSign := Direction;
      Radius := LimitMs;
      if Confidence >= 65 then Radius := Min(Radius, 80);
      if (Phrases >= 2) and (Confidence >= 80) then Radius := Min(Radius, 40);
      if (Phrases >= 3) and (Confidence >= 90) then Radius := Min(Radius, 20);
      WaitMs := Min(WaitMs, Radius);
    end
    else begin PreviousSign := 0; Agreed := 0; end;
  end
  else begin PreviousSign := 0; Agreed := 0; end;
  FillChar(Phrase, SizeOf(Phrase), 0);
  Samples := 0;
  Changes := 0;
  LastPitch := -1;
end;

function TPhoneTiming.PlanProbes(FrameUs, OriginUs, WaitUs: int64): int64;
const
  LeadUs = 180000;
begin
  if (NextProbeUs = 0) or (FrameUs - NextProbeUs > WaitUs + 3 * ProbeStepUs) then
    // Centre probes between timing-bin edges on the playback grid.
    NextProbeUs := OriginUs + ((FrameUs - OriginUs - LeadUs) div ProbeStepUs) *
      ProbeStepUs + TimingStep * 500;
  // Keep requesting fresh windows while the ordered reader waits for a
  // delayed reply. The 2 s deadline fits in the 128 slots at 20 ms each.
  Result := NextProbeUs + Max(Int64(0), (FrameUs - LeadUs - NextProbeUs) div
    ProbeStepUs) * ProbeStepUs;
end;

function TPhoneTiming.NeedsPitch(TimeMs: int64): boolean;
begin
  Result := (First < Used) and (TimeMs >= Notes[First].FirstMs - TimingBins * TimingStep);
end;

procedure TPhoneTiming.Observe(TimeMs: int64; Pitch: integer);
var I, J, Dist: integer;
    T: int64;
begin
  if TimeMs <= LastTime then Exit;
  LastTime := TimeMs;
  // Retire a note only once all competing offsets have passed it.
  while (First < Used) and (Notes[First].LastMs + TimingBins * TimingStep <= TimeMs) do
  begin
    Inc(First);
    if (First = Used) or (Notes[First].Line <> Notes[First-1].Line) then
    begin
      FinishPhrase;
      PhraseStart := First;
    end;
  end;
  if (Pitch < 0) or (First >= Used) or
    (TimeMs < Notes[First].FirstMs - TimingBins * TimingStep) then Exit;
  // Count each voiced sample once, even in overlaps. All candidates use
  // the same observations and gaps never contribute a pitch match.
  J := First;
  for I := TimingBins downto -TimingBins do
  begin
    T := TimeMs - I * TimingStep;
    while (J < Used) and (Notes[J].LastMs <= T) do Inc(J);
    if (J >= Used) or (Notes[J].FirstMs > T) then Continue;
    Dist := Abs((Pitch - Notes[J].Tone) mod 12);
    if Dist = 0 then Phrase[I] := Phrase[I] + 1
    else if (Dist = 1) or (Dist = 11) then Phrase[I] := Phrase[I] + 0.55;
  end;
  Inc(Samples);
  if (LastPitch >= 0) and (LastPitch <> Pitch) then Inc(Changes);
  LastPitch := Pitch;
  TryFirstFit;
end;
end.
