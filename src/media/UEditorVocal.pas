unit UEditorVocal;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, UMusic, UPath, UVocalWorker;

type
  TStemScore = record
    Normal, Golden, LineBonus: integer;
    Points: array[0..2] of integer;
  end;

  TVocalJob = record
    Mix, Vocal, Instrumental: IPath;
    FromMs, ToMs: integer;
    Key, Fragments: UTF8String;
  end;

  TVocalResult = record
    Start, SongSeconds: double;
    Pitch, Voice, Timing: TVocalSamples;
  end;

  TEditorVocal = class(TThread)
  private
    FWorker: TVocalWorker;
    FLineFailed: boolean;
    FLock: TRTLCriticalSection;
    FWake: PRTLEvent;
    FLineRevision: QWord;
    FDecoder: IAudioDecoder;
    FJob, FAudio: TVocalJob;
    FProgress: integer;
    FSongPitch: TVocalSamples;
    FResult: TVocalResult;
    FPreview: TAudioPlaybackStream;
    FBuffer: TMemoryStream;
    function Analyze(const Job: TVocalJob; PitchOnly: boolean): TVocalResult;
  protected
    procedure Execute; override;
  public
    constructor Create(Decoder: IAudioDecoder);
    destructor Destroy; override;
    function Query(const Job: TVocalJob; out Data: TVocalResult): boolean;
    function SongPitch(const Audio: TVocalJob; out Pitch: TVocalSamples): integer;
    procedure Stop;
    procedure RetryFailedLine;
    procedure SetPreviewVolume(Percent: integer);
    procedure Preview(const Data: TVocalResult; First, Last: double; VolumePercent: integer);
  end;

function EstimateStemScore(const Track: TLines; BPM, GapMs: double;
  const Pitch: TVocalSamples): TStemScore;
function VocalTone(const Data: TVocalResult; First, Last: double; Target: integer;
  out Tone: integer): boolean;

implementation

uses Math, UVocalStream, ULog, UNote;

function EstimateStemScore(const Track: TLines; BPM, GapMs: double;
  const Pitch: TVocalSamples): TStemScore;
const NotePool = MAX_SONG_SCORE - MAX_SONG_LINE_BONUS;
var
  I, J, B, D, Factor, Index, Distance, LineCount: integer;
  Weight, Golden, LineWeight, Value: Int64;
  Earned, Hits: array[0..2] of Int64;
  Bonus: array[0..2] of double;
  First, Last, Step, Center, UnitPoints: double;
begin
  Result := Default(TStemScore);
  if BPM <= 0 then Exit;
  Step := 60 / BPM;
  Weight := 0;
  Golden := 0;
  LineCount := 0;
  for I := 0 to High(Track.Lines) do
    for J := 0 to High(Track.Lines[I].Notes) do
      with Track.Lines[I].Notes[J] do
      begin
        if ScoreExcluded or (Duration <= 0) then Continue;
        Value := Int64(Duration) * ScoreFactor[NoteType];
        Inc(Weight, Value);
        if NoteType in [ntGolden, ntRapGolden] then Inc(Golden, Value);
      end;
  if Weight <= 0 then Exit;
  UnitPoints := NotePool / Weight;
  Result.Golden := Round(UnitPoints * Golden);
  Result.Normal := NotePool - Result.Golden;
  Result.LineBonus := MAX_SONG_LINE_BONUS;
  if Length(Pitch) = 0 then Exit;
  FillChar(Earned, SizeOf(Earned), 0);
  FillChar(Bonus, SizeOf(Bonus), 0);
  for I := 0 to High(Track.Lines) do
  begin
    FillChar(Hits, SizeOf(Hits), 0);
    LineWeight := 0;
    for J := 0 to High(Track.Lines[I].Notes) do
      with Track.Lines[I].Notes[J] do
      begin
        Factor := ScoreFactor[NoteType];
        if ScoreExcluded or (Factor <= 0) or (Duration <= 0) then Continue;
        Inc(LineWeight, Int64(Duration) * Factor);
        First := GapMs / 1000 + StartBeat * Step;
        Last := First + Duration * Step;
        // The contour is sampled at 100 Hz with a centered 64 ms window.
        // Keep it inside the note where possible, as in live scoring.
        for B := Max(0, Ceil(-First / Step - 0.5)) to
          Min(Duration - 1, Floor((Length(Pitch)*0.01 - First) / Step)) do
        begin
          Center := First + (B + 0.5) * Step;
          if Last - First >= 0.070 then
            Center := EnsureRange(Center, First + 0.035, Last - 0.035);
          Index := Round(Center * 100);
          if (Index < 0) or (Index >= Length(Pitch)) or (Pitch[Index] < -50) then Continue;
          Distance := Abs((Round(Pitch[Index]) - Tone) mod 12);
          Distance := Min(Distance, 12 - Distance);
          if IsUnpitchedNote(NoteType) then Distance := 0;
          for D := 0 to 2 - Distance do Inc(Hits[D], Factor);
        end;
      end;
    if LineWeight = 0 then Continue;
    Inc(LineCount);
    for D := 0 to 2 do
    begin
      Inc(Earned[D], Hits[D]);
      Bonus[D] := Bonus[D] + CalculateLinePerfection(Hits[D] * UnitPoints, LineWeight * UnitPoints);
    end;
  end;
  if LineCount > 0 then
    for D := 0 to 2 do
      Result.Points[D] := Round(Earned[D]*UnitPoints + MAX_SONG_LINE_BONUS*Bonus[D]/LineCount);
end;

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
      // Returning to A via B discards A's previous result even if the
      // background scanner never saw B. The key alone cannot track this.
      Inc(FLineRevision);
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

function TEditorVocal.SongPitch(const Audio: TVocalJob; out Pitch: TVocalSamples): integer;
begin
  EnterCriticalSection(FLock);
  try
    if FAudio.Key <> Audio.Key then
    begin
      FAudio := Audio;
      FSongPitch := nil;
      FProgress := 0;
      RTLEventSetEvent(FWake);
    end;
    Pitch := FSongPitch;
    Result := FProgress;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TEditorVocal.Execute;
const Block = 360; // 3.6 s of pitch, with 200 ms context on either side
var
  Job: TVocalJob;
  Data: TVocalResult;
  Worker: TVocalWorker;
  AudioKey: UTF8String;
  LineRevision, HandledRevision: QWord;
  Scan: TVocalSamples;
  Cursor, N, Offset, Progress: integer;
  Foreground: boolean;
begin
  Cursor := 0;
  Progress := 0;
  AudioKey := '';
  HandledRevision := 0;
  while not Terminated do
  begin
    EnterCriticalSection(FLock);
    LineRevision := FLineRevision;
    Foreground := LineRevision <> HandledRevision;
    if Foreground then
      Job := FJob
    else
      Job := FAudio;
    LeaveCriticalSection(FLock);
    if not Foreground and (AudioKey <> Job.Key) then
    begin
      AudioKey := Job.Key;
      Cursor := 0;
      Scan := nil;
      Progress := 0;
    end;
    if (Job.Key = '') or (not Foreground and ((Progress < 0) or (Progress = 100))) then
    begin
      RTLEventWaitFor(FWake);
      Continue;
    end;
    try
      if not Assigned(FWorker) then
      begin
        Worker := TVocalWorker.Create;
        EnterCriticalSection(FLock);
        FWorker := Worker;
        LeaveCriticalSection(FLock);
      end;
      if Terminated then Exit;
      if not Foreground then
      begin
        Job.FromMs := Max(0, Cursor*10 - 200);
        Job.ToMs := Job.FromMs + 4000;
      end;
      Data := Analyze(Job, not Foreground);
      if not Foreground then
      begin
        // Only publish an immutable, complete contour. A partial score
        // would silently count all unprocessed lines as misses.
        if (Cursor = 0) and (Data.SongSeconds > 0) and (Data.SongSeconds <= 7200) then
          SetLength(Scan, Ceil(Data.SongSeconds * 100));
        Offset := Cursor - Job.FromMs div 10;
        N := Min(Block, Length(Scan) - Cursor);
        Progress := -1;
        if (N > 0) and (Length(Data.Pitch) >= Offset + N) then
        begin
          Move(Data.Pitch[Offset], Scan[Cursor], N * SizeOf(Single));
          Inc(Cursor, N);
          Progress := Cursor * 100 div Length(Scan);
        end;
      end;
      EnterCriticalSection(FLock);
      if Foreground then
      begin
        if FLineRevision = LineRevision then
        begin
          FResult := Data;
          FLineFailed := Length(Data.Pitch) = 0;
          HandledRevision := LineRevision;
        end;
      end
      else if FAudio.Key = AudioKey then
      begin
        FProgress := Progress;
        if Progress = 100 then FSongPitch := Scan;
      end;
      LeaveCriticalSection(FLock);
    except
      on E: Exception do
      begin
        if not Terminated then Log.LogError(E.Message, 'Editor vocal analysis');
        EnterCriticalSection(FLock);
        if Foreground then
        begin
          HandledRevision := LineRevision;
          if FLineRevision = LineRevision then FLineFailed := true;
        end
        else
        begin
          Progress := -1;
          if FAudio.Key = AudioKey then FProgress := -1;
        end;
        FreeAndNil(FWorker);
        LeaveCriticalSection(FLock);
      end;
    end;
  end;
end;

function TEditorVocal.Analyze(const Job: TVocalJob; PitchOnly: boolean): TVocalResult;
var
  Rate, OtherRate, Kind, I, Count, Marks: integer;
  PCM, Other, Answer: TVocalSamples;
  MixStart, OtherStart, Seconds: double;

  function ReadPart(const Name: IPath; out SampleRate: integer; out Origin: double): TVocalSamples;
  var Source: TAudioDecodeStream; Frames: integer;
  begin
    Result := nil;
    if not Assigned(Name) then Exit;
    Source := FDecoder.Open(Name);
    if not Assigned(Source) then Exit;
    try
      if not VocalFormat(Source.GetAudioFormatInfo) then Exit;
      if (Name = Job.Mix) or (Name = Job.Vocal) then Seconds := Source.Length;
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
  Seconds := 0;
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
  if PitchOnly then
  begin
    Result.SongSeconds := Seconds;
    Result.Pitch := FWorker.Request(Kind + 2, Rate, PCM);
    Exit;
  end;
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
