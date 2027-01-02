unit UVocalStream;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, UMusic, UPath, UVocalWorker;

type
  TVocalBlock = record
    First: Int64;
    Data: TVocalSamples;
    FinalBlock: boolean;
  end;

  TVocalProducer = class(TThread)
  private
    FLock: TRTLCriticalSection;
    FWorker: TVocalWorker;
    FDecoder: IAudioDecoder;
    FName: IPath;
    FRate: integer;
    FPosition: Int64;
    FInitial: double;
    FDeadline: QWord;
    FReadyUntil: Int64;
    FBlocks: array[0..3] of TVocalBlock;
    function BindRate(Rate: integer): boolean;
    procedure Produce(Source: TAudioSourceStream);
  protected
    procedure Execute; override;
  public
    constructor Create(Decoder: IAudioDecoder; const Name: IPath; Rate: integer; Position: double);
    destructor Destroy; override;
    function Buffering(Lead: double): boolean;
    function PreparedFor(const Name: IPath; Position: double): boolean;
    function Matches(const Name: IPath; Rate: integer): boolean;
    function Find(Position: Int64; out Block: TVocalBlock): boolean;
  end;

  TVocalStream = class(TAudioSourceStream)
  private
    FSource: TAudioSourceStream;
    FProducer: TVocalProducer;
    FPosition, FStartFrame: Int64;
    FRate: integer;
    FAmount: single;
    FTarget: longint;
    FCurrent, FNext: TVocalBlock;
    FStarted, FLate: boolean;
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
    constructor Create(Source: TAudioSourceStream; Decoder: IAudioDecoder; const Name: IPath; Prepared: TVocalProducer = nil);
    destructor Destroy; override;
    procedure SetShare(Value: single);
    function GetAudioFormatInfo: TAudioFormatInfo; override;
    function ReadData(Buffer: PByte; BufferSize: integer): integer; override;
    procedure Close; override;
  end;

function VocalFormat(F: TAudioFormatInfo): boolean;
function ReadStereo(Source: TAudioSourceStream; var PCM: TVocalSamples; Offset, Count: integer;
  Owner: TThread): integer;

implementation

uses Math, ULog;

function VocalFormat(F: TAudioFormatInfo): boolean;
begin
  Result := Assigned(F) and (F.Channels in [1, 2]) and
    (F.SampleRate >= 8000) and (F.SampleRate <= 192000) and
    (F.Format in [asfS16, asfS32, asfFloat]);
end;

function Sample(P: PByte; F: TAudioSampleFormat): single; inline;
begin
  case F of
    asfS16: Result := PSmallInt(P)^ / 32768.0;
    asfS32: Result := PLongInt(P)^ / 2147483648.0;
    else Result := PSingle(P)^;
  end;
end;

function ReadStereo(Source: TAudioSourceStream; var PCM: TVocalSamples; Offset, Count: integer;
  Owner: TThread): integer;
var
  Buf: array[0..32767] of byte;
  F: TAudioFormatInfo;
  I, N, Empty, Dest: integer;
begin
  F := Source.GetAudioFormatInfo;
  Result := 0;
  Empty := 0;
  while (Result < Count) and not Source.EOF and not Owner.CheckTerminated do
  begin
    N := Source.ReadData(@Buf, Min(SizeOf(Buf), (Count - Result) * F.FrameSize));
    if Source.Error or (N < 0) or (N mod F.FrameSize <> 0) then
      raise EReadError.Create('Vocal source read failed');
    if N = 0 then
    begin
      Inc(Empty);
      if Empty >= 100 then raise EReadError.Create('Vocal source stalled');
      Sleep(1);
      Continue;
    end;
    Empty := 0;
    I := 0;
    while I < N do
    begin
      Dest := 2 * (Offset + Result);
      PCM[Dest] := Sample(@Buf[I], F.Format);
      PCM[Dest+1] := Sample(@Buf[I + F.FrameSize - F.SampleSize], F.Format);
      Inc(Result);
      Inc(I, F.FrameSize);
    end;
  end;
end;

constructor TVocalProducer.Create(Decoder: IAudioDecoder; const Name: IPath; Rate: integer; Position: double);
begin
  inherited Create(true);
  InitCriticalSection(FLock);
  FDecoder := Decoder;
  FName := Name;
  FInitial := Max(0.0, Position);
  if Rate > 0 then BindRate(Rate);
  // Budget includes the screen fade. Continue with the mix if the model stalls.
  FDeadline := GetTickCount64 + 3500;
  Start;
end;

destructor TVocalProducer.Destroy;
begin
  Terminate;
  EnterCriticalSection(FLock);
  if Assigned(FWorker) then FWorker.Cancel;
  LeaveCriticalSection(FLock);
  WaitFor;
  FWorker.Free;
  DoneCriticalSection(FLock);
  inherited;
end;

// Either the preview-independent decoder or playback can open first.
function TVocalProducer.BindRate(Rate: integer): boolean;
begin
  EnterCriticalSection(FLock);
  try
    if FRate = 0 then
    begin
      FRate := Rate;
      FPosition := Round(FInitial * Rate);
    end;
    Result := FRate = Rate;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TVocalProducer.Buffering(Lead: double): boolean;
var Required: double;
begin
  // The intro may already contain singing. Require the opening audio even
  // with a long intro, then use that intro to buffer the following blocks.
  if Finished or (GetTickCount64 >= FDeadline) then Exit(false);
  // With the minimum three seconds before the first note, aim for 2.5 s
  // ready. Each extra second of intro reduces that target down to 750 ms.
  Required := FInitial + EnsureRange(5.5 - Lead, 0.75, 2.5);
  EnterCriticalSection(FLock);
  Result := (FRate = 0) or (FReadyUntil < Round(Required * FRate));
  LeaveCriticalSection(FLock);
end;

function TVocalProducer.PreparedFor(const Name: IPath; Position: double): boolean;
begin
  Result := not Finished and (FName.ToNative = Name.ToNative) and
    (Abs(FInitial - Max(0.0, Position)) < 0.0005);
end;

function TVocalProducer.Matches(const Name: IPath; Rate: integer): boolean;
begin
  Result := (FName.ToNative = Name.ToNative) and BindRate(Rate);
end;

function TVocalProducer.Find(Position: Int64; out Block: TVocalBlock): boolean;
var I: integer;
begin
  Result := false;
  if TryEnterCriticalSection(FLock) = 0 then Exit;
  try
    FPosition := Position;
    for I := 0 to High(FBlocks) do
      if (Position >= FBlocks[I].First) and
         (Position < FBlocks[I].First + Length(FBlocks[I].Data) div 2) then
      begin
        Block := FBlocks[I];
        Exit(true);
      end;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TVocalProducer.Execute;
var Source: TAudioDecodeStream; Worker: TVocalWorker;
begin
  try
    Source := FDecoder.Open(FName);
    if not Assigned(Source) then Exit;
    try
      if not VocalFormat(Source.GetAudioFormatInfo) or
        not BindRate(Round(Source.GetAudioFormatInfo.SampleRate)) then Exit;
      Worker := TVocalWorker.Create;
      EnterCriticalSection(FLock);
      FWorker := Worker;
      LeaveCriticalSection(FLock);
      if not Terminated then Produce(Source);
    finally
      Source.Free;
    end;
  except
    on E: Exception do if not Terminated then Log.LogError(E.Message, 'Vocal separation');
  end;
end;

procedure TVocalProducer.Produce(Source: TAudioSourceStream);
var
  PCM, Voice, Tail: TVocalSamples;
  Block: TVocalBlock;
  Frames, Shared, Step, Kept, N, I, Slot: integer;
  First, Wanted, Cursor, Last: Int64;
  Fade: single;
begin
  Frames := 4 * FRate;
  Shared := Round(Frames * 0.18);
  Step := Frames - Shared;
  SetLength(PCM, 2 * Frames);
  First := 0;
  Tail := nil;
  Kept := 0;
  Last := High(Int64);
  while not Terminated do
  begin
    EnterCriticalSection(FLock);
    Cursor := FPosition;
    LeaveCriticalSection(FLock);
    Wanted := (Cursor div Step) * Step;
    // Keep the preceding overlap for a seek, even when it falls at a seam.
    if (First > Wanted + 3 * Step) or (First + Step < Wanted) then
    begin
      First := Max(Int64(0), Wanted - Step);
      Source.Position := First / FRate;
      Kept := 0;
      Last := High(Int64);
    end;
    if (First > Wanted + 2 * Step) or (First >= Last) then
    begin
      Sleep(15);
      Continue;
    end;
    N := Kept + ReadStereo(Source, PCM, Kept, Frames - Kept, Self);
    if Terminated then Exit;
    if N <= Kept then
    begin
      // A decoder may signal EOF only on the next read after an exact block.
      if Kept > 0 then
      begin
        Block.First := First;
        Block.Data := Tail;
        Block.FinalBlock := true;
        EnterCriticalSection(FLock);
        FBlocks[(First div Step) mod Length(FBlocks)] := Block;
        FReadyUntil := High(Int64);
        LeaveCriticalSection(FLock);
      end;
      Last := First;
      Continue;
    end;
    if N < Frames then FillChar(PCM[N*2], (Frames-N)*8, 0);
    Voice := FWorker.Request(1, FRate, PCM);
    if Length(Voice) <> Length(PCM) then Exit;
    if Kept > 0 then
      for I := 0 to Shared - 1 do
      begin
        Fade := 0.5 - 0.5 * Cos(Pi * I / (Shared-1));
        Voice[2*I] := Tail[2*I] + Fade * (Voice[2*I] - Tail[2*I]);
        Voice[2*I+1] := Tail[2*I+1] + Fade * (Voice[2*I+1] - Tail[2*I+1]);
      end;
    if (N < Frames) or Source.EOF then Last := First + N;
    Block.First := First;
    Block.FinalBlock := Last < High(Int64);
    if Block.FinalBlock then Block.Data := Copy(Voice, 0, N*2)
    else Block.Data := Copy(Voice, 0, Step*2);
    Slot := (First div Step) mod Length(FBlocks);
    EnterCriticalSection(FLock);
    FBlocks[Slot] := Block;
    if Block.FinalBlock then FReadyUntil := High(Int64)
    else FReadyUntil := First + Step;
    LeaveCriticalSection(FLock);
    Tail := Copy(Voice, Step*2, Shared*2);
    Move(PCM[Step*2], PCM[0], Shared*8);
    Kept := Shared;
    if Last < High(Int64) then First := Last
    else Inc(First, Step);
  end;
end;

constructor TVocalStream.Create(Source: TAudioSourceStream; Decoder: IAudioDecoder; const Name: IPath; Prepared: TVocalProducer);
begin
  inherited Create;
  FSource := Source;
  FRate := Round(Source.GetAudioFormatInfo.SampleRate);
  if Assigned(Prepared) and Prepared.Matches(Name, FRate) then
    FProducer := Prepared
  else
  begin
    Prepared.Free;
    FProducer := TVocalProducer.Create(Decoder, Name, FRate, 0);
  end;
end;

destructor TVocalStream.Destroy;
begin
  Close;
  inherited;
end;

procedure TVocalStream.Close;
begin
  FreeAndNil(FProducer);
  FreeAndNil(FSource);
end;

procedure TVocalStream.SetShare(Value: single);
begin
  InterlockedExchange(FTarget, Round(1000 * (1 - Value)));
end;

function TVocalStream.ReadData(Buffer: PByte; BufferSize: integer): integer;
var
  F: TAudioFormatInfo;
  Goal, V, Y, Delta: single;
  Frame, Offset, N, C, Remaining, Ramp: integer;
  Starving: boolean;
begin
  Result := FSource.ReadData(Buffer, BufferSize);
  if Result <= 0 then Exit;
  F := FSource.GetAudioFormatInfo;
  Frame := 0;
  Ramp := FRate div 20;
  if FPosition < FStartFrame then
  begin
    Frame := Min(Int64(Result div F.FrameSize), FStartFrame - FPosition);
    Inc(Buffer, Frame * F.FrameSize);
    Inc(FPosition, Frame);
  end;
  while Frame < Result div F.FrameSize do
  begin
    // Keep an immutable block across callbacks. Contention with the producer
    // publishing a future block must not briefly restore the original mix.
    if (FPosition < FCurrent.First) or
       (FPosition >= FCurrent.First + System.Length(FCurrent.Data) div 2) then
      if (FNext.First = FPosition) and (FNext.Data <> nil) then
      begin
        FCurrent := FNext;
        FNext.Data := nil;
      end
      else if not FProducer.Find(FPosition, FCurrent) then
      begin
        FLate := true;
        FStarted := true;
        FAmount := 0;
        Inc(FPosition, Result div F.FrameSize - Frame);
        Exit;
      end;
    Offset := FPosition - FCurrent.First;
    Remaining := System.Length(FCurrent.Data) div 2 - Offset;
    N := Min(Result div F.FrameSize - Frame, Remaining);
    Goal := InterlockedCompareExchange(FTarget, 0, 0) / 1000;
    // Pin the next block before reaching a seam. If the producer really is
    // behind, ease back to the mix instead of dropping the subtraction in
    // a single sample. Retry until the next block is available.
    if not FCurrent.FinalBlock and (Remaining <= N + Ramp) and (FNext.Data = nil) then
      FProducer.Find(FPosition + Remaining, FNext);
    Starving := not FCurrent.FinalBlock and (FNext.Data = nil);
    if Starving and (Remaining > Ramp) then
    begin
      N := Min(N, Remaining - Ramp);
      Starving := false;
    end;
    if not FStarted then FAmount := Goal;
    FStarted := true;
    if Starving then
    begin
      Goal := 0;
      Delta := FAmount / Remaining;
      FLate := true;
    end
    else if FLate then Delta := 4.0/FRate
    else Delta := 50.0/FRate;
    while N > 0 do
    begin
      FAmount := FAmount + EnsureRange(Goal - FAmount, -Delta, Delta);
      if not Starving and (Abs(Goal - FAmount) < 0.00001) then FLate := false;
      for C := 0 to F.Channels-1 do
      begin
        if FAmount <> 0 then
        begin
          V := FCurrent.Data[2*Offset+C];
          if F.Channels = 1 then V := (V + FCurrent.Data[2*Offset+1]) * 0.5;
          Y := Sample(Buffer, F.Format) - FAmount * V;
          case F.Format of
            asfS16: PSmallInt(Buffer)^ := Round(EnsureRange(Y * 32768.0, -32768.0, 32767.0));
            asfS32: PLongInt(Buffer)^ := Round(EnsureRange(Y * 2147483648.0, -2147483648.0, 2147483647.0));
            asfFloat: PSingle(Buffer)^ := Y;
          end;
        end;
        Inc(Buffer, F.SampleSize);
      end;
      Inc(Frame);
      Inc(FPosition);
      Inc(Offset);
      Dec(N);
    end;
  end;
end;

function TVocalStream.GetAudioFormatInfo: TAudioFormatInfo;
begin Result := FSource.GetAudioFormatInfo; end;
function TVocalStream.IsEOF: boolean;
begin Result := FSource.EOF; end;
function TVocalStream.IsError: boolean;
begin Result := FSource.Error; end;
function TVocalStream.GetLength: real;
begin Result := FSource.Length; end;
function TVocalStream.GetPosition: real;
begin Result := FSource.Position; end;
procedure TVocalStream.SetPosition(Time: real);
var B: TVocalBlock;
begin
  FSource.Position := Time;
  // The decoder inserts silence before zero or an explicit song start.
  FPosition := Round(Time * FRate);
  FProducer.Find(Max(FStartFrame, FPosition), B);
  FCurrent := B;
  FNext.Data := nil;
  FStarted := false;
  FLate := false;
  FAmount := 0;
end;
function TVocalStream.GetStartTime: real;
begin Result := FSource.StartTime; end;
procedure TVocalStream.SetStartTime(Time: real);
begin
  FSource.StartTime := Time;
  FStartFrame := Max(Int64(0), Round(Time * FRate));
end;
function TVocalStream.GetLoop: boolean;
begin Result := FSource.Loop; end;
procedure TVocalStream.SetLoop(Enabled: boolean);
begin FSource.Loop := Enabled; end;

end.
