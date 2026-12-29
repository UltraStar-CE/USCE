unit ULoudness;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

const
  LoudnessTarget = -18.0;

type
  TLoudness = record
    LUFS, Peak: double;
    function Valid: boolean;
    function Gain: single;
  end;

  // BS.1770 K weighting and gated integrated loudness for mono and stereo.
  TLoudnessMeter = class
  private type
    TBiquad = record
      B0, B1, B2, A1, A2, Z1, Z2: double;
      function Filter(X: double): double; inline;
    end;
  private
    Shelf, HighPass: array[0..1] of TBiquad;
    Sums: array[0..3] of double;
    Blocks: array of double;
    Count, Frames, Step, Channels: integer;
    Peak: double;
    function MeanAbove(Gate: double): double;
  public
    constructor Create(Rate, ChannelCount: integer);
    procedure AddSample(Channel: integer; Sample: double);
    function Measure(out Value: TLoudness): boolean;
  end;

  // One per music playback, shared by both vocal mixes. The worker only
  // publishes a target. All ramp state belongs to the audio callback.
  ITrackGain = interface
    procedure Publish(Gain: single);
    function ForBuffer(Number: QWord; Seconds: double): single;
  end;

  TTrackGain = class(TInterfacedObject, ITrackGain)
  private
    Target: longint;
    LastBuffer: QWord;
    Current: single;
    Started: boolean;
  public
    procedure Publish(Gain: single);
    function ForBuffer(Number: QWord; Seconds: double): single;
  end;

implementation

uses Math;

function TLoudness.Valid: boolean;
begin
  Result := (Peak > 0) and (Peak <= 64) and (LUFS >= -70) and (LUFS <= 60);
end;

function TLoudness.Gain: single;
begin
  if not Valid then Exit(1);
  // Limit boosts to 6 dB, attenuation to 12 dB unless peak safety needs
  // more. Leave 1 dB of sample peak headroom.
  Result := Min(Power(10, EnsureRange(LoudnessTarget - LUFS, -12.0, 6.0) / 20),
    0.891250938 / Peak);
end;

function TLoudnessMeter.TBiquad.Filter(X: double): double;
begin
  Result := B0 * X + Z1;
  Z1 := B1 * X - A1 * Result + Z2;
  Z2 := B2 * X - A2 * Result;
end;

constructor TLoudnessMeter.Create(Rate, ChannelCount: integer);
var
  K, Q, D, V, M: double;
begin
  inherited Create;
  Channels := ChannelCount;
  Step := Round(Rate / 10);
  K := Tan(Pi * 1681.974450955533 / Rate);
  Q := 0.7071752369554196;
  V := Power(10, 3.999843853973347 / 20);
  M := Power(V, 0.4996667741545416);
  D := 1 + K/Q + K*K;
  with Shelf[0] do
  begin
    B0 := (V + M*K/Q + K*K) / D;
    B1 := 2 * (K*K - V) / D;
    B2 := (V - M*K/Q + K*K) / D;
    A1 := 2 * (K*K - 1) / D;
    A2 := (1 - K/Q + K*K) / D;
  end;
  K := Tan(Pi * 38.13547087602444 / Rate);
  Q := 0.5003270373238773;
  D := 1 + K/Q + K*K;
  with HighPass[0] do
  begin
    B0 := 1;
    B1 := -2;
    B2 := 1;
    A1 := 2 * (K*K - 1) / D;
    A2 := (1 - K/Q + K*K) / D;
  end;
  Shelf[1] := Shelf[0];
  HighPass[1] := HighPass[0];
end;

procedure TLoudnessMeter.AddSample(Channel: integer; Sample: double);
var
  Weighted: double;
begin
  if Abs(Sample) > Peak then Peak := Abs(Sample);
  Weighted := HighPass[Channel].Filter(Shelf[Channel].Filter(Sample));
  Sums[3] := Sums[3] + Weighted * Weighted;
  if Channel <> Channels - 1 then Exit;
  Inc(Frames);
  if Frames mod Step <> 0 then Exit;
  // Overlapping 400 ms windows at 100 ms intervals. Store only energies.
  if Frames >= 4 * Step then
  begin
    if Count = Length(Blocks) then SetLength(Blocks, Count + 1024);
    Blocks[Count] := (Sums[0] + Sums[1] + Sums[2] + Sums[3]) / (4 * Step);
    Inc(Count);
  end;
  Sums[0] := Sums[1];
  Sums[1] := Sums[2];
  Sums[2] := Sums[3];
  Sums[3] := 0;
end;

function TLoudnessMeter.MeanAbove(Gate: double): double;
var
  I, Included: integer;
begin
  Result := 0;
  Included := 0;
  for I := 0 to Count - 1 do
    if Blocks[I] > Gate then
    begin
      Result := Result + Blocks[I];
      Inc(Included);
    end;
  if Included > 0 then Result := Result / Included;
end;

function TLoudnessMeter.Measure(out Value: TLoudness): boolean;
var
  FloorEnergy, Mean: double;
begin
  Value := Default(TLoudness);
  FloorEnergy := Power(10, (-70 + 0.691) / 10);
  Mean := MeanAbove(FloorEnergy);
  Mean := MeanAbove(Max(FloorEnergy, Mean / 10));
  if Mean <= 0 then Exit(false);
  Value.LUFS := -0.691 + 10 * Log10(Mean);
  Value.Peak := Peak;
  Result := Value.Valid;
end;

procedure TTrackGain.Publish(Gain: single);
begin
  InterlockedExchange(Target, Round(Gain * 1000000));
end;

function TTrackGain.ForBuffer(Number: QWord; Seconds: double): single;
var
  Goal, Factor: double;
begin
  if Started and (Number = LastBuffer) then Exit(Current);
  LastBuffer := Number;
  Goal := InterlockedCompareExchange(Target, 0, 0) / 1000000;
  if Goal <= 0 then Goal := 1;
  if not Started then
    Current := Goal
  else if Abs(Current - Goal) > 0.000001 then
  begin
    // At most 3 dB per second when analysis finishes during playback.
    Factor := Power(10, 3 * Seconds / 20);
    Current := EnsureRange(Goal, Current / Factor, Current * Factor);
  end;
  Started := true;
  Result := Current;
end;

end.
