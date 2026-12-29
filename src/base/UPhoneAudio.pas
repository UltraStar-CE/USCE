{ Optional in-process phone PCM receiver. No web server or Node runtime. }
unit UPhoneAudio;

{$IFDEF FPC}{$MODE Delphi}{$H+}{$ENDIF}

interface

uses SysUtils, Dynlibs, UAudioCalibrationSessions, URemoteMicSlots;

const
  PhoneGateUnknown = 0;
  PhoneGateBelow = 1;
  PhoneGateAbove = 2;
  PhoneGateRecoverable = 3;

type
  TPhoneCursor = record
    EndSample, Epoch, Flags: LongWord;
  end;
  PPhoneCursor = ^TPhoneCursor;
  TPaPollCursor = function(Context: pointer; ExpectedId: PAnsiChar; Samples: pointer;
    Capacity: longint; Generation: PLongWord; Gates: PByte; Cursor: PPhoneCursor): longint; cdecl;
  TPaWindowCursor = function(Context: pointer; ExpectedId: PAnsiChar; EndHostUs: Int64;
    Samples: pointer; Count: LongWord; Gate: PLongInt; Cursor: PPhoneCursor): longint; cdecl;
  TPaCreate = function(Url, Ice: PAnsiChar): pointer; cdecl;
  TPaDestroy = procedure(Context: pointer); cdecl;
  TPaPoll = function(Context: pointer; Samples: pointer; Capacity: longint): longint; cdecl;
  TPaPollGeneration = function(Context: pointer; Samples: pointer; Capacity: longint;
    Generation: PLongWord): longint; cdecl;
  TPaPollGates = function(Context: pointer; Samples: pointer; Capacity: longint;
    Generation: PLongWord; Gates: PByte): longint; cdecl;
  TPaCaptureWindow = function(Context: pointer; EndHostUs: Int64;
    Samples: pointer; Count: LongWord): longint; cdecl;
  TPaCaptureWindowGate = function(Context: pointer; EndHostUs: Int64;
    Samples: pointer; Count: LongWord; Gate: PLongInt): longint; cdecl;
  TPaPollOwner = function(Context: pointer; ExpectedId: PAnsiChar; Samples: pointer;
    Capacity: longint; Generation: PLongWord; Gates: PByte): longint; cdecl;
  TPaCaptureWindowOwner = function(Context: pointer; ExpectedId: PAnsiChar; EndHostUs: Int64;
    Samples: pointer; Count: LongWord; Gate: PLongInt): longint; cdecl;
  TPaStatus = function(Context: pointer; Buffer: PAnsiChar; Capacity: longint): longint; cdecl;
  TPaSetClock = procedure(Context: pointer; HostTimeUs: int64); cdecl;
  TPaVersion = function: longint; cdecl;
  TPaSignal = function(Context: pointer; Json: PAnsiChar): longint; cdecl;
  TPaPitchSend = function(Context: pointer; Session: Int64; Json: PAnsiChar): longint; cdecl;
  TPaPitchEvent = function(Context: pointer; Session: Int64; Buffer: PAnsiChar; Capacity: longint): longint; cdecl;
  TPhoneAudio = class
  private
    FLibrary: TLibHandle;
    FContexts: array[0..MaxPhoneMicSlots-1] of pointer;
    FSignalLock: TRTLCriticalSection;
    FError: string;
    FCalibration: TAudioCalibrationSessions;
    FCreate: TPaCreate;
    FDestroy: TPaDestroy;
    FPoll: TPaPoll;
    FPollGeneration: TPaPollGeneration;
    FPollGates: TPaPollGates;
    FCaptureWindow: TPaCaptureWindow;
    FCaptureWindowGate: TPaCaptureWindowGate;
    FPollCursor: TPaPollCursor;
    FWindowCursor: TPaWindowCursor;
    FPollOwner: TPaPollOwner;
    FCaptureWindowOwner: TPaCaptureWindowOwner;
    FPollCalibration: TPaPoll;
    FSetClock: TPaSetClock;
    FStatus: TPaStatus;
    FVersion: TPaVersion;
    FSignal: TPaSignal;
    FEvent: TPaStatus;
    FPitchSend: TPaPitchSend;
    FPitchEvent: TPaPitchEvent;
    function GetEnabled: boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function Start(const Url, Ice: UTF8String; const LibraryPath: string = ''): boolean;
    procedure Stop;
    function Poll(Samples: pointer; Capacity: integer; PlayerIndex: integer = 0): integer; overload;
    function Poll(Samples: pointer; Capacity, PlayerIndex: integer;
      out Generation: LongWord; Gates: PByte = nil; const ExpectedId: UTF8String = '';
      Cursor: PPhoneCursor = nil): integer; overload;
    function ReadCaptureWindow(PlayerIndex: integer; EndHostUs: Int64;
      Samples: pointer; Count: LongWord; out Gate: LongInt; const ExpectedId: UTF8String = '';
      Cursor: PPhoneCursor = nil): boolean;
    function SupportsOwnerChecks: boolean;
    function SupportsPitchCursor: boolean;
    function SupportsCaptureTimestamps: boolean;
    function SupportsPhoneThreshold: boolean;
    function PollCalibration(Samples: pointer; Capacity: integer; PlayerIndex: integer): integer;
    function Status(PlayerIndex: integer = 0): UTF8String;
    procedure Signal(const Json: UTF8String);
    function SendPitch(Index: integer; Session: Int64; const Json: UTF8String): boolean;
    function PitchEvent(Index: integer; Session: Int64): UTF8String;
    property Enabled: boolean read GetEnabled;
    property LastError: string read FError;
    property Calibration: TAudioCalibrationSessions read FCalibration;
  end;

function PhoneAudio: TPhoneAudio;

implementation

uses URemoteBridgeIPC, fpjson, jsonparser, UPhoneAudioSnapshot;

var Instance: TPhoneAudio;

function PhoneAudio: TPhoneAudio;
begin
  if Instance = nil then Instance := TPhoneAudio.Create;
  Result := Instance;
end;

function TPhoneAudio.GetEnabled: boolean;
begin
  Result := FContexts[0] <> nil;
end;

constructor TPhoneAudio.Create;
begin
  inherited;
  InitCriticalSection(FSignalLock);
  FCalibration := TAudioCalibrationSessions.Create;
end;

function TPhoneAudio.Start(const Url, Ice: UTF8String; const LibraryPath: string): boolean;
var Path: string;
    RelayUrl, IceServer: UTF8String;
    I, Last: integer;
begin
  Stop;
  FError := '';
  Path := LibraryPath;
  if Path = '' then
  begin
    {$IFDEF MSWINDOWS}Path := 'usce-phone-audio.dll';{$ENDIF}
    {$IFDEF DARWIN}Path := 'libusce-phone-audio.dylib';{$ENDIF}
    {$IFDEF UNIX}{$IFNDEF DARWIN}Path := 'libusce-phone-audio.so';{$ENDIF}{$ENDIF}
    Path := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0)))) + Path;
  end;
  FLibrary := LoadLibrary(Path);
  if FLibrary = NilHandle then
    FError := 'Cannot load native phone audio library: ' + Path
  else
  begin
    FSetClock := TPaSetClock(GetProcedureAddress(FLibrary, 'usce_pa_set_clock'));
    FVersion := TPaVersion(GetProcedureAddress(FLibrary, 'usce_pa_version'));
    FCreate := TPaCreate(GetProcedureAddress(FLibrary, 'usce_pa_create'));
    FDestroy := TPaDestroy(GetProcedureAddress(FLibrary, 'usce_pa_destroy'));
    FPoll := TPaPoll(GetProcedureAddress(FLibrary, 'usce_pa_poll'));
    FPollGeneration := TPaPollGeneration(GetProcedureAddress(FLibrary, 'usce_pa_poll_generation'));
    FPollGates := TPaPollGates(GetProcedureAddress(FLibrary, 'usce_pa_poll_gates'));
    FCaptureWindow := TPaCaptureWindow(GetProcedureAddress(FLibrary, 'usce_pa_capture_window'));
    FCaptureWindowGate := TPaCaptureWindowGate(GetProcedureAddress(FLibrary, 'usce_pa_capture_window_gate'));
    FPollCursor := TPaPollCursor(GetProcedureAddress(FLibrary, 'usce_pa_poll_cursor'));
    FWindowCursor := TPaWindowCursor(GetProcedureAddress(FLibrary, 'usce_pa_window_cursor'));
    FPollOwner := TPaPollOwner(GetProcedureAddress(FLibrary, 'usce_pa_poll_owner'));
    FCaptureWindowOwner := TPaCaptureWindowOwner(GetProcedureAddress(FLibrary, 'usce_pa_capture_window_owner'));
    FPollCalibration := TPaPoll(GetProcedureAddress(FLibrary, 'usce_pa_poll_calibration'));
    FStatus := TPaStatus(GetProcedureAddress(FLibrary, 'usce_pa_status'));
    FSignal := TPaSignal(GetProcedureAddress(FLibrary, 'usce_pa_signal'));
    FEvent := TPaStatus(GetProcedureAddress(FLibrary, 'usce_pa_event'));
    FPitchSend := TPaPitchSend(GetProcedureAddress(FLibrary, 'usce_pa_pitch_send'));
    FPitchEvent := TPaPitchEvent(GetProcedureAddress(FLibrary, 'usce_pa_pitch_event'));
    if not (Assigned(FVersion) and Assigned(FCreate) and Assigned(FDestroy) and
      Assigned(FSetClock) and Assigned(FPoll) and Assigned(FPollCalibration) and Assigned(FStatus) and Assigned(FSignal) and Assigned(FEvent)) then
      FError := 'Native phone audio library has an incomplete ABI'
    else if FVersion() <> 1 then
      FError := 'Native phone audio library ABI version mismatch'
    else
    begin
      RelayUrl := Url;
      IceServer := Ice;
      if RelayUrl = '' then RelayUrl := 'wss://usdx.at/ws/host';
      if IceServer = '' then IceServer := 'stun:stun.l.google.com:19302';
      Last := 0;
      if RelayUrl = 'ipc://' then Last := High(FContexts);
      for I := 0 to Last do
      begin
        FContexts[I] := FCreate(PAnsiChar(RelayUrl), PAnsiChar(IceServer));
        if FContexts[I] = nil then
        begin
          FError := 'Native phone audio receiver could not start';
          Stop;
          Break;
        end;
      end;
    end;
  end;
  Result := FContexts[0] <> nil;
  if not Result then Stop;
end;

procedure TPhoneAudio.Stop;
var I: integer;
begin
  EnterCriticalSection(FSignalLock);
  try
  for I := Low(FContexts) to High(FContexts) do
  begin
    if FContexts[I] <> nil then FDestroy(FContexts[I]);
    FContexts[I] := nil;
  end;
  if FLibrary <> NilHandle then UnloadLibrary(FLibrary);
  FLibrary := NilHandle;
  finally LeaveCriticalSection(FSignalLock); end;
end;

destructor TPhoneAudio.Destroy;
begin
  Stop;
  FCalibration.Free;
  DoneCriticalSection(FSignalLock);
  inherited;
end;

function TPhoneAudio.Poll(Samples: pointer; Capacity, PlayerIndex: integer): integer;
var Generation: LongWord;
begin
  Result := Poll(Samples, Capacity, PlayerIndex, Generation);
end;

function TPhoneAudio.Poll(Samples: pointer; Capacity, PlayerIndex: integer;
  out Generation: LongWord; Gates: PByte; const ExpectedId: UTF8String; Cursor: PPhoneCursor): integer;
var Buffer: array[0..131071] of AnsiChar;
    I, Count: integer;
begin
  if ExpectedId = '' then Result := 0 else Result := -1;
  Generation := 0;
  if Cursor <> nil then Cursor^ := Default(TPhoneCursor);
  if Enabled and (PlayerIndex >= 0) and (PlayerIndex <= High(FContexts)) and
    (FContexts[PlayerIndex] <> nil) then
  begin
    FSetClock(FContexts[PlayerIndex], int64(GetTickCount64) * 1000);
    if ExpectedId <> '' then
    begin
      if not SupportsOwnerChecks then Exit;
      if (Cursor <> nil) and Assigned(FPollCursor) and (Capacity mod 480 = 0) then
        Result := FPollCursor(FContexts[PlayerIndex], PAnsiChar(ExpectedId), Samples, Capacity, @Generation, Gates, Cursor)
      else Result := FPollOwner(FContexts[PlayerIndex], PAnsiChar(ExpectedId), Samples, Capacity, @Generation, Gates);
    end
    else if (Gates <> nil) and Assigned(FPollGates) then
      Result := FPollGates(FContexts[PlayerIndex], Samples, Capacity, @Generation, Gates)
    else if Assigned(FPollGeneration) then
      Result := FPollGeneration(FContexts[PlayerIndex], Samples, Capacity, @Generation)
    else
      Result := FPoll(FContexts[PlayerIndex], Samples, Capacity);
    if (Gates <> nil) and not Assigned(FPollGates) and (Result > 0) then FillChar(Gates^, Result, 0);
    for I := 1 to 128 do
    begin
      Count := FEvent(FContexts[PlayerIndex], @Buffer[0], Length(Buffer));
      if Count <= 0 then Break;
      RemoteBridgeIPC.SendJsonMessage(string(PAnsiChar(@Buffer[0])));
    end;
  end;
end;

function TPhoneAudio.SendPitch(Index: integer; Session: Int64; const Json: UTF8String): boolean;
begin
  Result := Enabled and Assigned(FPitchSend) and Assigned(FPitchEvent) and
    (Index >= 0) and (Index <= High(FContexts)) and (FContexts[Index] <> nil) and
    (FPitchSend(FContexts[Index], Session, PAnsiChar(Json)) = 1);
end;

function TPhoneAudio.PitchEvent(Index: integer; Session: Int64): UTF8String;
var Buffer: array[0..2047] of AnsiChar;
begin
  Result := '';
  if Enabled and Assigned(FPitchEvent) and (Index >= 0) and
     (Index <= High(FContexts)) and (FContexts[Index] <> nil) and
     (FPitchEvent(FContexts[Index], Session, @Buffer[0], Length(Buffer)) > 0) then
    Result := UTF8String(PAnsiChar(@Buffer[0]));
end;

function TPhoneAudio.SupportsCaptureTimestamps: boolean;
begin
  Result := Enabled and Assigned(FCaptureWindow);
end;

function TPhoneAudio.SupportsPhoneThreshold: boolean;
begin
  Result := SupportsCaptureTimestamps and Assigned(FCaptureWindowGate) and Assigned(FPollGates);
end;

function TPhoneAudio.SupportsPitchCursor: boolean;
begin
  Result := SupportsOwnerChecks and Assigned(FWindowCursor) and Assigned(FPollCursor);
end;

function TPhoneAudio.SupportsOwnerChecks: boolean;
begin
  Result := Enabled and Assigned(FPollOwner) and Assigned(FCaptureWindowOwner);
end;

function TPhoneAudio.ReadCaptureWindow(PlayerIndex: integer; EndHostUs: Int64;
  Samples: pointer; Count: LongWord; out Gate: LongInt; const ExpectedId: UTF8String; Cursor: PPhoneCursor): boolean;
begin
  if Cursor <> nil then Cursor^ := Default(TPhoneCursor);
  Gate := PhoneGateUnknown;
  if not SupportsCaptureTimestamps or (PlayerIndex < 0) or
    (PlayerIndex > High(FContexts)) or (FContexts[PlayerIndex] = nil) then Exit(false);
  if ExpectedId <> '' then
  begin
    if not SupportsOwnerChecks then Exit(false);
    if (Cursor <> nil) and Assigned(FWindowCursor) then
      Exit(FWindowCursor(FContexts[PlayerIndex], PAnsiChar(ExpectedId),
        EndHostUs, Samples, Count, @Gate, Cursor) = 1);
    Result := FCaptureWindowOwner(FContexts[PlayerIndex], PAnsiChar(ExpectedId),
      EndHostUs, Samples, Count, @Gate) = 1;
  end
  else if Assigned(FCaptureWindowGate) then
    Result := FCaptureWindowGate(FContexts[PlayerIndex], EndHostUs, Samples, Count, @Gate) = 1
  else
    Result := FCaptureWindow(FContexts[PlayerIndex], EndHostUs, Samples, Count) = 1;
end;

function TPhoneAudio.PollCalibration(Samples: pointer; Capacity: integer; PlayerIndex: integer): integer;
begin
  Result := 0;
  if Enabled and (PlayerIndex >= 0) and (PlayerIndex <= High(FContexts)) and
    (FContexts[PlayerIndex] <> nil) then
    Result := FPollCalibration(FContexts[PlayerIndex], Samples, Capacity);
end;

procedure TPhoneAudio.Signal(const Json: UTF8String);
var Data: TJSONData; Obj: TJSONObject; Owners: TPhoneSnapshotOwners;
    I, Slot, OriginalSlot: integer; Kind, Text: UTF8String;
begin
  EnterCriticalSection(FSignalLock);
  try
  if not Enabled then Exit;
  Data := nil;
  try
    try
      Data := GetJSON(string(Json));
      if Data.JSONType <> jtObject then Exit;
      Obj := TJSONObject(Data);
      Kind := UTF8String(Obj.Get('type', ''));
      if Kind = 'remote.players.snapshot' then
      begin
        if not ReadPhoneSnapshot(Obj, Owners) then Exit;
        for I := Low(FContexts) to High(FContexts) do
          if FContexts[I] <> nil then
          begin
            Text := PhoneLaneSnapshot(Owners[I]);
            FSignal(FContexts[I], PAnsiChar(Text));
          end;
        Exit;
      end;
      OriginalSlot := Obj.Get('slot', 0);
      for I := Low(FContexts) to High(FContexts) do
      begin
        if FContexts[I] = nil then Continue;
        // These fields originate in the authenticated relay's roster, never in PCM.
        if (Kind = 'audio.pcm') or (Kind = 'audio.calibration.pcm') or (Copy(Kind, 1, 4) = 'p2p.') then
          if OriginalSlot <> I + 1 then Continue;
        if Obj.IndexOfName('slot') >= 0 then
        begin
          Slot := 0;
          if OriginalSlot = I + 1 then Slot := 1;
          Obj.Integers['slot'] := Slot;
        end;
        Text := UTF8String(Obj.AsJSON);
        FSignal(FContexts[I], PAnsiChar(Text));
      end;
    except
      // Malformed signaling must not terminate the bridge reader thread.
    end;
  finally
    Data.Free;
  end;
  finally LeaveCriticalSection(FSignalLock); end;
end;

function TPhoneAudio.Status(PlayerIndex: integer): UTF8String;
var Buffer: array[0..2047] of AnsiChar;
begin
  Result := '';
  if Enabled and (PlayerIndex >= 0) and (PlayerIndex <= High(FContexts)) and
    (FContexts[PlayerIndex] <> nil) and
    (FStatus(FContexts[PlayerIndex], @Buffer[0], Length(Buffer)) >= 0) then
    Result := PAnsiChar(@Buffer[0]);
end;

finalization
  FreeAndNil(Instance);
end.
