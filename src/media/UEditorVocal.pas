unit UEditorVocal;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, UMusic, UPath, UVocalWorker;

type
  TVocalJob = record
    Mix, Vocal, Instrumental: IPath;
    FromMs, ToMs: integer;
    Key, Fragments: UTF8String;
  end;

  TVocalResult = record
    Start: double;
    Pitch, Voice, Timing: TVocalSamples;
  end;

  TEditorVocal = class(TThread)
  private
    FWorker: TVocalWorker;
    FLineFailed: boolean;
    FLock: TRTLCriticalSection;
    FWake: PRTLEvent;
    FDecoder: IAudioDecoder;
    FJob: TVocalJob;
    FResult: TVocalResult;
    FPreview: TAudioPlaybackStream;
    FBuffer: TMemoryStream;
    function Analyze(const Job: TVocalJob): TVocalResult;
  protected
    procedure Execute; override;
  public
    constructor Create(Decoder: IAudioDecoder);
    destructor Destroy; override;
    function Query(const Job: TVocalJob; out Data: TVocalResult): boolean;
    procedure Stop;
    procedure RetryFailedLine;
    procedure SetPreviewVolume(Percent: integer);
    procedure Preview(const Data: TVocalResult; First, Last: double; VolumePercent: integer);
  end;

function VocalTone(const Data: TVocalResult; First, Last: double; Target: integer;
  out Tone: integer): boolean;

implementation

uses Math, UVocalStream, ULog;

constructor TEditorVocal.Create(Decoder: IAudioDecoder);
begin
  inherited Create(true);
  InitCriticalSection(FLock);
  FDecoder := Decoder;
  FWake := RTLEventCreate;
  Start;
end;

destructor TEditorVocal.Destroy;
begin
  Stop;
  Terminate;
  RTLEventSetEvent(FWake);
  EnterCriticalSection(FLock);
  if Assigned(FWorker) then FWorker.Cancel;
  LeaveCriticalSection(FLock);
  WaitFor;
  FWorker.Free;
  RTLEventDestroy(FWake);
  DoneCriticalSection(FLock);
  inherited;
end;

procedure TEditorVocal.RetryFailedLine;
begin
  // Only an explicit preview/apply action retries, never the draw loop.
  EnterCriticalSection(FLock);
  if FLineFailed then FJob.Key := '';
  LeaveCriticalSection(FLock);
end;

function TEditorVocal.Query(const Job: TVocalJob; out Data: TVocalResult): boolean;
begin
  EnterCriticalSection(FLock);
  try
    if FJob.Key <> Job.Key then
    begin
      FJob := Job;
      FLineFailed := false;
      FResult := Default(TVocalResult);
      RTLEventSetEvent(FWake);
    end;
    Data := FResult;
    Result := Length(Data.Pitch) > 0;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TEditorVocal.Execute;
var Job: TVocalJob; Data: TVocalResult; Worker: TVocalWorker;
begin
  while not Terminated do
  begin
    RTLEventWaitFor(FWake);
    if Terminated then Exit;
    EnterCriticalSection(FLock);
    Job := FJob;
    LeaveCriticalSection(FLock);
    try
      if not Assigned(FWorker) then
      begin
        Worker := TVocalWorker.Create;
        EnterCriticalSection(FLock);
        FWorker := Worker;
        LeaveCriticalSection(FLock);
      end;
      if Terminated then Exit;
      Data := Analyze(Job);
      EnterCriticalSection(FLock);
      if FJob.Key = Job.Key then
      begin
        FResult := Data;
        FLineFailed := Length(Data.Pitch) = 0;
      end;
      LeaveCriticalSection(FLock);
    except
      on E: Exception do
      begin
        if not Terminated then Log.LogError(E.Message, 'Editor vocal analysis');
        EnterCriticalSection(FLock);
        if FJob.Key = Job.Key then FLineFailed := true;
        FreeAndNil(FWorker);
        LeaveCriticalSection(FLock);
      end;
    end;
  end;
end;

function TEditorVocal.Analyze(const Job: TVocalJob): TVocalResult;
var
  Rate, OtherRate, Kind, I, Count, Marks: integer;
  PCM, Other, Answer: TVocalSamples;
  MixStart, OtherStart: double;

  function ReadPart(const Name: IPath; out SampleRate: integer; out Origin: double): TVocalSamples;
  var Source: TAudioDecodeStream; Frames: integer;
  begin
    Result := nil;
    if not Assigned(Name) then Exit;
    Source := FDecoder.Open(Name);
    if not Assigned(Source) then Exit;
    try
      if not VocalFormat(Source.GetAudioFormatInfo) then Exit;
      Origin := Source.StartTime;
      SampleRate := Round(Source.GetAudioFormatInfo.SampleRate);
      Frames := Round((Job.ToMs - Job.FromMs) * 0.001 * SampleRate);
      Source.Position := Job.FromMs / 1000;
      SetLength(Result, Frames*2);
      Frames := ReadStereo(Source, Result, 0, Frames, Self);
      SetLength(Result, Frames*2);
    finally
      Source.Free;
    end;
  end;

begin
  Result := Default(TVocalResult);
  if (Job.ToMs <= Job.FromMs) or (Job.ToMs - Job.FromMs > 16000) then Exit;
  PCM := ReadPart(Job.Vocal, Rate, MixStart);
  Kind := 3;
  if PCM = nil then
  begin
    PCM := ReadPart(Job.Mix, Rate, MixStart);
    if (PCM = nil) or Terminated then Exit;
    Other := ReadPart(Job.Instrumental, OtherRate, OtherStart);
    if (Other <> nil) and (Rate = OtherRate) and (Length(Other) >= Length(PCM)) and
      (Abs(MixStart - OtherStart) * Rate < 0.5) then
      for I := 0 to High(PCM) do PCM[I] := PCM[I] - Other[I]
    else if VocalRuntimeInstalled('vocalsplit') then Kind := 2
    else Exit;
  end;
  if Terminated then Exit;
  Answer := FWorker.Request(Kind, Rate, PCM, Job.Fragments);
  if Length(Answer) < 2 then Exit;
  Count := Round(Answer[0]);
  Marks := Round(Answer[1]);
  if (Count < 1) or (Marks < 0) or (Marks mod 3 <> 0) or
    (2 + Count + Marks >= Length(Answer)) then Exit;
  Result.Start := Job.FromMs / 1000;
  Result.Pitch := Copy(Answer, 2, Count);
  Result.Timing := Copy(Answer, 2+Count, Marks);
  Result.Voice := Copy(Answer, 2+Count+Marks, Length(Answer));
end;

procedure TEditorVocal.Stop;
begin
  FreeAndNil(FPreview);
  FreeAndNil(FBuffer);
end;

procedure TEditorVocal.SetPreviewVolume(Percent: integer);
var Volume: single;
begin
  Volume := EnsureRange(Percent, 0, 100) / 100;
  if Assigned(FPreview) and (FPreview.Volume <> Volume) then
    FPreview.Volume := Volume;
end;

procedure TEditorVocal.Preview(const Data: TVocalResult; First, Last: double; VolumePercent: integer);
var A, B: integer; Format: TAudioFormatInfo;
begin
  Stop;
  A := Max(0, Round((First - Data.Start) * 44100)) * 2;
  B := Min(Length(Data.Voice), Round((Last - Data.Start) * 44100) * 2);
  if A >= B then Exit;
  FBuffer := TMemoryStream.Create;
  FBuffer.WriteBuffer(Data.Voice[A], (B-A)*SizeOf(single));
  FBuffer.Position := 0;
  Format := TAudioFormatInfo.Create(2, 44100, asfFloat);
  try
    FPreview := AudioPlayback.OpenSoundBuffer(FBuffer, Format);
    SetPreviewVolume(VolumePercent);
    if Assigned(FPreview) then FPreview.Play;
  finally
    Format.Free;
  end;
end;

function VocalTone(const Data: TVocalResult; First, Last: double; Target: integer;
  out Tone: integer): boolean;
var I, T, Best, N: integer; Hits: array[0..11] of integer;
begin
  FillChar(Hits, SizeOf(Hits), 0);
  Best := 0;
  Tone := Target;
  N := 0;
  for I := Max(0, Ceil((First-Data.Start)*100)) to
    Min(High(Data.Pitch), Ceil((Last-Data.Start)*100)-1) do
    if Data.Pitch[I] > -50 then
    begin
      T := (Round(Data.Pitch[I]) + 120) mod 12;
      Inc(Hits[T]);
      Inc(N);
      if Hits[T] > Best then
      begin
        Best := Hits[T];
        Tone := T + 12 * Round((Target - T) / 12);
      end;
    end;
  Result := (Best >= 3) and (2 * Best >= N);
end;

end.
