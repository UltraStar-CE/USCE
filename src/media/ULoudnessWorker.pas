unit ULoudnessWorker;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses Classes, SysUtils, UMusic, UPath, ULoudness;

type
  TAudioFileStamp = record
    Size, Modified: Int64;
  end;

  // Only the most recently opened song is interesting. The worker never
  // shares a decoder cursor with playback or reopens the preview's original file.
  TLoudnessWorker = class(TThread)
  private
    FLock: TRTLCriticalSection;
    FWake: PRTLEvent;
    FDecoder: IAudioDecoder;
    FCachePath: UTF8String;
    FPending: IPath;
    FMedia: TBytes;
    FSnapshot: IAudioFileSource;
    FPreviewModified: Int64;
    FGain: ITrackGain;
    FAnalyzeAfter: QWord;
    FGeneration: longint;
    function Current(Generation: longint): boolean;
    function Analyze(const Name: IPath; const Media: TBytes; const Snapshot: IAudioFileSource;
      Generation: longint; out Value: TLoudness): boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const Decoder: IAudioDecoder; const CachePath: UTF8String);
    destructor Destroy; override;
    procedure Schedule(const Name: IPath; const Gain: ITrackGain;
      const Media: TBytes = nil; const Snapshot: IAudioFileSource = nil; PreviewModified: Int64 = -1);
  end;

function GetAudioFileStamp(const Name: IPath; out Info: TAudioFileStamp): boolean;

implementation

uses SQLite3, {$IFDEF UNIX}BaseUnix{$ELSE}UFilesystem{$ENDIF}, Math;

function GetAudioFileStamp(const Name: IPath; out Info: TAudioFileStamp): boolean;
var
  {$IFDEF UNIX}Details: Stat;{$ELSE}Search: TSytemSearchRec;{$ENDIF}
begin
  {$IFDEF UNIX}
  // FindFirst treats literal '?' and '*' in Unix filenames as patterns.
  Result := fpStat(Name.ToNative, Details) = 0;
  if not Result then Exit;
  Info.Size := Details.st_size;
  Info.Modified := Details.st_mtime;
  Result := (Info.Size > 0) and fpS_ISREG(Details.st_mode);
  {$ELSE}
  Result := FileSystem.FindFirst(Name, faAnyFile, Search) = 0;
  if not Result then Exit;
  try
    Info.Size := Search.Size;
    Info.Modified := Search.Time;
    Result := (Info.Size > 0) and ((Search.Attr and faDirectory) = 0);
  finally
    FileSystem.FindClose(Search);
  end;
  {$ENDIF}
end;

// Only the worker accesses this optional, disposable database. A read-only
// profile or a broken cache must not prevent measurement or playback.
function OpenCache(const Name: UTF8String): TSQLiteDB;
var
  Stmt: TSQLiteStmt;
  Tail: PAnsiChar;
begin
  Result := nil;
  if SQLite3_Open(PAnsiChar(Name), Result) = SQLITE_OK then
    if SQLite3_Prepare_v2(Result, 'CREATE TABLE IF NOT EXISTS loudness_v1 (' +
      'path TEXT PRIMARY KEY, size INTEGER, modified INTEGER, lufs REAL, peak REAL)',
      -1, Stmt, Tail) = SQLITE_OK then
    try
      if SQLite3_Step(Stmt) = SQLITE_DONE then Exit;
    finally
      SQLite3_Finalize(Stmt);
    end;
  if Result <> nil then SQLite3_Close(Result);
  Result := nil;
end;

function CacheEntry(DB: TSQLiteDB; const Name: UTF8String; const Info: TAudioFileStamp;
  var Value: TLoudness; Store: boolean): boolean;
const
  Query: array[boolean] of PAnsiChar = (
    'SELECT lufs, peak FROM loudness_v1 WHERE path=? AND size=? AND modified=?',
    'INSERT OR REPLACE INTO loudness_v1(path,size,modified,lufs,peak) VALUES(?,?,?,?,?)');
var
  Stmt: TSQLiteStmt;
  Tail: PAnsiChar;
begin
  Result := false;
  if (DB = nil) or (SQLite3_Prepare_v2(DB, Query[Store], -1, Stmt, Tail) <> SQLITE_OK) then Exit;
  try
    if (sqlite3_bind_text(Stmt, 1, PAnsiChar(Name), Length(Name), nil) <> SQLITE_OK) or
       (sqlite3_bind_int64(Stmt, 2, Info.Size) <> SQLITE_OK) or
       (sqlite3_bind_int64(Stmt, 3, Info.Modified) <> SQLITE_OK) then Exit;
    if Store then
    begin
      if (sqlite3_bind_double(Stmt, 4, Value.LUFS) <> SQLITE_OK) or
         (sqlite3_bind_double(Stmt, 5, Value.Peak) <> SQLITE_OK) then Exit;
      Result := SQLite3_Step(Stmt) = SQLITE_DONE;
    end
    else if SQLite3_Step(Stmt) = SQLITE_ROW then
    begin
      Value.LUFS := SQLite3_ColumnDouble(Stmt, 0);
      Value.Peak := SQLite3_ColumnDouble(Stmt, 1);
      Result := Value.Valid;
    end;
  finally
    SQLite3_Finalize(Stmt);
  end;
end;

constructor TLoudnessWorker.Create(const Decoder: IAudioDecoder; const CachePath: UTF8String);
begin
  inherited Create(true);
  InitCriticalSection(FLock);
  FWake := RTLEventCreate;
  FDecoder := Decoder;
  FCachePath := CachePath;
  Start;
end;

destructor TLoudnessWorker.Destroy;
begin
  Terminate;
  RTLEventSetEvent(FWake);
  WaitFor;
  RTLEventDestroy(FWake);
  DoneCriticalSection(FLock);
  inherited;
end;

procedure TLoudnessWorker.Schedule(const Name: IPath; const Gain: ITrackGain;
  const Media: TBytes; const Snapshot: IAudioFileSource; PreviewModified: Int64);
const
  PreviewDelayMs = 250;
begin
  EnterCriticalSection(FLock);
  try
    InterlockedIncrement(FGeneration);
    FPending := Name;
    FGain := Gain;
    FMedia := Media;
    FSnapshot := Snapshot;
    FPreviewModified := PreviewModified;
    FAnalyzeAfter := 0;
    if (Media <> nil) or (Snapshot <> nil) then FAnalyzeAfter := GetTickCount64 + PreviewDelayMs;
  finally
    LeaveCriticalSection(FLock);
  end;
  RTLEventSetEvent(FWake);
end;

function TLoudnessWorker.Current(Generation: longint): boolean;
begin
  Result := not Terminated and (InterlockedCompareExchange(FGeneration, 0, 0) = Generation);
end;

function TLoudnessWorker.Analyze(const Name: IPath; const Media: TBytes; const Snapshot: IAudioFileSource;
  Generation: longint; out Value: TLoudness): boolean;
var
  Stream: TAudioDecodeStream;
  Format: TAudioFormatInfo;
  Meter: TLoudnessMeter;
  Buffer: array[0..32767] of byte;
  N, I, Channel, EmptyReads: integer;
  Sample: double;
begin
  Result := false;
  Stream := FDecoder.Open(Name, Media, Snapshot);
  if Stream = nil then Exit;
  try
    Format := Stream.GetAudioFormatInfo;
    if (Format = nil) or not (Format.Channels in [1, 2]) or
       (Format.SampleRate < 8000) or (Format.SampleRate > 384000) or
       not (Format.Format in [asfU8, asfS16, asfS32, asfFloat]) then Exit;
    Meter := TLoudnessMeter.Create(Round(Format.SampleRate), Format.Channels);
    try
      EmptyReads := 0;
      while Current(Generation) do
      begin
        N := Stream.ReadData(@Buffer[0], SizeOf(Buffer));
        if not Current(Generation) then Exit;
        if Stream.Error or (N < 0) or (N mod Format.FrameSize <> 0) then Exit;
        I := 0;
        while I < N do
          for Channel := 0 to Format.Channels - 1 do
          begin
            case Format.Format of
              asfU8: Sample := (integer(Buffer[I]) - 128) / 128;
              asfS16: Sample := PSmallInt(@Buffer[I])^ / 32768.0;
              asfS32: Sample := PLongInt(@Buffer[I])^ / 2147483648.0;
              asfFloat: Sample := PSingle(@Buffer[I])^;
              else Exit;
            end;
            if not (Abs(Sample) <= 64) then Exit;
            Meter.AddSample(Channel, Sample);
            Inc(I, Format.SampleSize);
          end;
        if Stream.EOF then Exit(Meter.Measure(Value));
        // A 10 ms FFmpeg packet queue timeout is not EOF. Bound the
        // retries so a stalled source cannot tie up the worker forever.
        if N = 0 then
        begin
          Inc(EmptyReads);
          if EmptyReads >= 100 then Exit;
          Sleep(1);
        end
        else
          EmptyReads := 0;
      end;
    finally
      Meter.Free;
    end;
  finally
    Stream.Free;
  end;
end;

procedure TLoudnessWorker.Execute;
var
  DB: TSQLiteDB;
  Name: IPath;
  Media: TBytes;
  Snapshot: IAudioFileSource;
  Gain: ITrackGain;
  Key: UTF8String;
  Info, After: TAudioFileStamp;
  PreviewModified: Int64;
  Generation: longint;
  AnalyzeAfter, NowMs: QWord;
  Value: TLoudness;
begin
  DB := OpenCache(FCachePath);
  try
    while not Terminated do
    begin
      // The preview timer can consume a wakeup. Always check the latest
      // request before sleeping again.
      EnterCriticalSection(FLock);
      try
        Name := FPending;
        Media := FMedia;
        Snapshot := FSnapshot;
        PreviewModified := FPreviewModified;
        FMedia := nil;
        FSnapshot := nil;
        Gain := FGain;
        Generation := FGeneration;
        AnalyzeAfter := FAnalyzeAfter;
        FPending := nil;
        FGain := nil;
      finally
        LeaveCriticalSection(FLock);
      end;
      if Name = nil then
      begin
        RTLEventWaitFor(FWake);
        Continue;
      end;
      try
        Name := Name.GetAbsolutePath;
        Key := Name.ToUTF8;
        if not GetAudioFileStamp(Name, Info) then Continue;
        // Never look up or store an old preview under a replacement file's
        // cache key, even if an editor kept the file size unchanged.
        if ((Media <> nil) or (Snapshot <> nil)) and
           ((PreviewModified = -1) or (Info.Modified <> PreviewModified)) then Continue;
        if (Media <> nil) and (Length(Media) <> Info.Size) then Continue;
        if (Snapshot <> nil) and (Snapshot.GetSize <> Info.Size) then Continue;
        if not CacheEntry(DB, Key, Info, Value, false) then
        begin
          // Delay only uncached previews. A replacement or stop wakes us
          // immediately, even when the new track is already cached.
          while Current(Generation) do
          begin
            NowMs := GetTickCount64;
            if NowMs >= AnalyzeAfter then Break;
            RTLEventWaitFor(FWake, LongInt(AnalyzeAfter - NowMs));
          end;
          if not Current(Generation) or not Analyze(Name, Media, Snapshot, Generation, Value) then Continue;
          if not Current(Generation) or not GetAudioFileStamp(Name, After) or (After.Size <> Info.Size) or
             (After.Modified <> Info.Modified) then Continue;
          CacheEntry(DB, Key, Info, Value, true);
        end;
        if Current(Generation) then Gain.Publish(Value.Gain);
      except
        // Analysis is optional. Leave this playback at its original gain.
        on E: Exception do Continue;
      end;
    end;
  finally
    if DB <> nil then SQLite3_Close(DB);
  end;
end;

end.
