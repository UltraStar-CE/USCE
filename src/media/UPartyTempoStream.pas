unit UPartyTempoStream;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses UMusic, UPartyTempo;

type
  { The backend sees ordinary PCM and a linear playback clock. This source maps
    that clock to the chart and uses overlapping, unresampled PCM grains during
    the changed section. Both song mixes follow the same clock mapping. }
  TPartyTempoStream = class(TAudioSourceStream)
  private
    FSource: TAudioSourceStream;
    FPlan: TPartyTempo;
    FFormat: TAudioFormatInfo;
    FPCM, FOutput, FTail, FSpare: array of byte;
    FPitch: double;
    FBase, FFrame, FFirst, FLast: int64;
    FFrames, FReady, FUsed, FOverlap, FHop, FSearch, FTailFrames: integer;
    procedure BufferThrough(Frame: int64);
    procedure MakeBlock;
    procedure PitchGrain(Offset, Frames, FrameSize: integer);
    function Sample(Data: PByte): double;
    procedure Store(Data: PByte; Value: double);
  protected
    function IsEOF: boolean; override;
    function IsError: boolean; override;
    function GetLength: real; override;
    function GetPosition: real; override;
    procedure SetPosition(Time: real); override;
    function GetStartTime: real; override;
    procedure SetStartTime(Time: real); override;
    function GetLoop: boolean; override;
    procedure SetLoop(Enabled: boolean); override;
  public
    class function Supports(Format: TAudioFormatInfo): boolean; static;
    constructor Create(Source: TAudioSourceStream; const Plan: TPartyTempo);
    destructor Destroy; override;
    function GetReplayGain: single; override;
    function HasReplayGain: boolean; override;
    function GetAudioFormatInfo: TAudioFormatInfo; override;
    function ReadData(Buffer: PByte; BufferSize: integer): integer; override;
    procedure Close; override;
  end;

implementation

uses Math, SysUtils;

class function TPartyTempoStream.Supports(Format: TAudioFormatInfo): boolean;
begin
  Result := Assigned(Format) and (Format.Channels > 0) and
    (Format.SampleRate >= 8000) and (Format.SampleRate <= 384000) and
    (Format.Format in [asfU8, asfS16, asfS32, asfFloat, asfDouble]);
end;

constructor TPartyTempoStream.Create(Source: TAudioSourceStream; const Plan: TPartyTempo);
begin
  inherited Create;
  FSource := Source;
  FFormat := Source.GetAudioFormatInfo;
  FPlan := Plan;
  FFirst := Round(Plan.Start * FFormat.SampleRate);
  FPitch := 1;
  if Plan.KeyEnd > Plan.Start then FPitch := Power(2, 2 / 12);
  FLast := Round((Plan.Start + Plan.Duration) * FFormat.SampleRate);
  FHop := Round(0.030 * FFormat.SampleRate);
  FOverlap := Round(0.012 * FFormat.SampleRate);
  FSearch := Round(0.006 * FFormat.SampleRate);
  SetLength(FPCM, 4 * (FHop + FOverlap + FSearch) * FFormat.FrameSize);
  SetLength(FOutput, FHop * FFormat.FrameSize);
  SetLength(FTail, FOverlap * FFormat.FrameSize);
  if FPitch <> 1 then SetLength(FSpare, System.Length(FTail));
end;

destructor TPartyTempoStream.Destroy;
begin
  Close;
  inherited Destroy;
end;

procedure TPartyTempoStream.Close;
begin
  FreeAndNil(FSource);
end;

function TPartyTempoStream.HasReplayGain: boolean;
begin
  Result := FSource.HasReplayGain;
end;

function TPartyTempoStream.GetReplayGain: single;
begin
  Result := FSource.GetReplayGain;
end;

function TPartyTempoStream.GetAudioFormatInfo: TAudioFormatInfo;
begin
  Result := FFormat;
end;

function TPartyTempoStream.GetLength: real;
begin
  Result := FPlan.ToPlayback(FSource.Length);
end;

function TPartyTempoStream.GetPosition: real;
begin
  Result := FFrame / FFormat.SampleRate;
end;

procedure TPartyTempoStream.SetPosition(Time: real);
begin
  FFrame := Round(Time * FFormat.SampleRate);
  FBase := Round(FPlan.ToSong(GetPosition) * FFormat.SampleRate);
  FSource.Position := FBase / FFormat.SampleRate;
  FFrames := 0;
  FReady := 0;
  FUsed := 0;
  FTailFrames := 0;
end;

function TPartyTempoStream.GetStartTime: real;
begin
  Result := FPlan.ToPlayback(FSource.StartTime);
end;

procedure TPartyTempoStream.SetStartTime(Time: real);
begin
  FSource.StartTime := FPlan.ToSong(Time);
end;

function TPartyTempoStream.GetLoop: boolean;
begin
  Result := false;
end;

procedure TPartyTempoStream.SetLoop(Enabled: boolean);
begin
  // Playback streams own looping and reset this source through Position.
end;

function TPartyTempoStream.IsEOF: boolean;
begin
  Result := (FUsed >= FReady) and
    (FSource.EOF and (Round(FPlan.ToSong(GetPosition) * FFormat.SampleRate) >= FBase + FFrames));
end;

function TPartyTempoStream.IsError: boolean;
begin
  Result := FSource.Error;
end;

procedure TPartyTempoStream.BufferThrough(Frame: int64);
var
  Needed, Bytes, Read: integer;
begin
  Needed := Frame - FBase;
  while (Needed > FFrames) and not FSource.EOF and not FSource.Error do
  begin
    Bytes := (Needed - FFrames) * FFormat.FrameSize;
    Read := FSource.ReadData(@FPCM[FFrames * FFormat.FrameSize], Bytes);
    if Read <= 0 then Exit;
    Inc(FFrames, Read div FFormat.FrameSize);
  end;
end;

function TPartyTempoStream.Sample(Data: PByte): double;
begin
  case FFormat.Format of
    asfU8: Result := Data^ - 128;
    asfS16: Result := PSmallInt(Data)^;
    asfS32: Result := PLongInt(Data)^;
    asfFloat: Result := PSingle(Data)^;
    asfDouble: Result := PDouble(Data)^;
  else
    Result := 0;
  end;
end;

procedure TPartyTempoStream.Store(Data: PByte; Value: double);
begin
  case FFormat.Format of
    asfU8: Data^ := Round(Value + 128);
    asfS16: PSmallInt(Data)^ := Round(Value);
    asfS32: PLongInt(Data)^ := Round(Value);
    asfFloat: PSingle(Data)^ := Value;
    asfDouble: PDouble(Data)^ := Value;
  end;
end;

// Resample within each grain, keeping its output length and the next
// grain's nominal start fixed. Use the same phase on every channel.
procedure TPartyTempoStream.PitchGrain(Offset, Frames, FrameSize: integer);
var
  I, Channel, Source, ByteIndex: integer;
  Target: PByte;
  Fraction, A, B: double;
begin
  FTailFrames := Min(FOverlap, Floor((FFrames - Offset - 1) / FPitch) - Frames);
  FTailFrames := Max(0, FTailFrames);
  for I := 0 to Frames + FTailFrames - 1 do
  begin
    Source := Trunc(I * FPitch);
    Fraction := I * FPitch - Source;
    if I < Frames then Target := @FOutput[I * FrameSize]
    else Target := @FTail[(I - Frames) * FrameSize];
    for Channel := 0 to FFormat.Channels - 1 do
    begin
      ByteIndex := (Offset + Source) * FrameSize + Channel * FFormat.SampleSize;
      A := Sample(@FPCM[ByteIndex]);
      B := Sample(@FPCM[ByteIndex + FrameSize]);
      Store(@Target[Channel * FFormat.SampleSize], A + Fraction * (B - A));
    end;
  end;
end;

procedure TPartyTempoStream.MakeBlock;
var
  Expected, Keep, Position: int64;
  Frames, FrameSize, Offset, Candidate, Best, I, Channel, Step, OffsetBytes, ReferenceOffset: integer;
  Stretching, Pitching: boolean;
  Needed, OldTail: integer;
  Previous: array of byte;
  A, B, Weight, Dot, EnergyA, EnergyB, Score, BestScore, Energy: double;
begin
  FUsed := 0;
  FReady := 0;
  Frames := FHop;
  Stretching := (FFrame >= FFirst) and (FFrame < FLast);
  Pitching := Stretching and (FPitch <> 1);
  if FFrame < FFirst then Frames := Min(Frames, FFirst - FFrame)
  else if Stretching then Frames := Min(Frames, FLast - FFrame);
  Expected := Round(FPlan.ToSong(GetPosition) * FFormat.SampleRate);
  FrameSize := FFormat.FrameSize;
  Keep := Min(Expected, FBase + FFrames);
  if Stretching then Keep := Max(FBase, Keep - FSearch);
  Offset := Keep - FBase;
  if Offset > 0 then
  begin
    Dec(FFrames, Offset);
    if FFrames > 0 then Move(FPCM[Offset * FrameSize], FPCM[0], FFrames * FrameSize);
    FBase := Keep;
  end;
  Position := Expected;
  if Stretching then
  begin
    Needed := Frames + FOverlap;
    if Pitching then Needed := Ceil(Needed * FPitch) + 1;
    BufferThrough(Expected + FSearch + Needed);
    if FTailFrames > 0 then
    begin
      Offset := Expected - FBase;
      Best := Offset;
      BestScore := -2;
      Step := Max(1, Round(FFormat.SampleRate / 12000));
      // A track may be silent on the first channel.
      EnergyA := 0;
      ReferenceOffset := 0;
      for Channel := 0 to FFormat.Channels - 1 do
      begin
        OffsetBytes := Channel * FFormat.SampleSize;
        Energy := 0;
        I := 0;
        while I < FTailFrames do
        begin
          A := Sample(@FTail[I * FrameSize + OffsetBytes]);
          Energy := Energy + A * A;
          Inc(I, Step);
        end;
        if Energy > EnergyA then
        begin
          EnergyA := Energy;
          ReferenceOffset := OffsetBytes;
        end;
      end;
      // Find the best phase match with the previous grain's unplayed tail.
      Candidate := Max(0, Offset - FSearch);
      while Candidate <= Min(Offset + FSearch, FFrames - Needed) do
      begin
        Dot := 0;
        EnergyB := 0;
        I := 0;
        while I < FTailFrames do
        begin
          A := Sample(@FTail[I * FrameSize + ReferenceOffset]);
          B := Sample(@FPCM[(Candidate + Trunc(I * FPitch)) * FrameSize + ReferenceOffset]);
          Dot := Dot + A * B;
          EnergyB := EnergyB + B * B;
          Inc(I, Step);
        end;
        if (EnergyA > 0) and (EnergyB > 0) then
        begin
          Score := Dot / Sqrt(EnergyA * EnergyB) - 0.03 * Abs(Candidate - Offset) / FSearch;
          if Score > BestScore then
          begin
            BestScore := Score;
            Best := Candidate;
          end;
        end;
        Inc(Candidate, Step);
      end;
      Position := FBase + Best;
    end;
  end
  else
    BufferThrough(Expected + Frames);
  Offset := Position - FBase;
  Frames := Min(Frames, FFrames - Offset);
  if Pitching and (FFrames - Offset < Ceil(Frames * FPitch) + 1) then
    Pitching := false; // truncated audio: drain the final partial grain unmodified
  if Frames <= 0 then Exit;
  OldTail := FTailFrames;
  Previous := FTail;
  if Pitching then
  begin
    FTail := FSpare;
    FSpare := Previous;
    PitchGrain(Offset, Frames, FrameSize);
  end
  else
    Move(FPCM[Offset * FrameSize], FOutput[0], Frames * FrameSize);
  for I := 0 to Min(Frames, OldTail) - 1 do
  begin
    Weight := (I + 1) / (Min(Frames, OldTail) + 1);
    for Channel := 0 to FFormat.Channels - 1 do
    begin
      OffsetBytes := I * FrameSize + Channel * FFormat.SampleSize;
      A := Sample(@Previous[OffsetBytes]);
      B := Sample(@FOutput[OffsetBytes]);
      Store(@FOutput[OffsetBytes], A + (B - A) * Weight);
    end;
  end;
  FReady := Frames;
  if Pitching then Exit;
  FTailFrames := 0;
  if Stretching then
  begin
    FTailFrames := Min(FOverlap, FFrames - Offset - Frames);
    if FTailFrames > 0 then
      Move(FPCM[(Offset + Frames) * FrameSize], FTail[0], FTailFrames * FrameSize);
  end;
end;

function TPartyTempoStream.ReadData(Buffer: PByte; BufferSize: integer): integer;
var
  Frames, Count: integer;
begin
  Result := 0;
  Frames := BufferSize div FFormat.FrameSize;
  while Frames > 0 do
  begin
    if FUsed >= FReady then MakeBlock;
    Count := Min(Frames, FReady - FUsed);
    if Count <= 0 then Exit;
    Move(FOutput[FUsed * FFormat.FrameSize], Buffer[Result], Count * FFormat.FrameSize);
    Inc(Result, Count * FFormat.FrameSize);
    Inc(FUsed, Count);
    Inc(FFrame, Count);
    Dec(Frames, Count);
  end;
end;

end.
