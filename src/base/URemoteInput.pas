{* UltraStar Deluxe - Karaoke Game
 *
 * Phone microphone assignments and calibration identities.
 *}

unit URemoteInput;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  sdl2,
  SysUtils,
  URemoteMicSlots;

const
  REMOTE_INPUT_MAX_PLAYERS = MaxPhoneMicSlots;

type
  TRemotePlayerBuffer = class
  private
    FLock: PSDL_Mutex;
    FPlayerId: UTF8String;
    FMicrophoneCalibrationId: UTF8String;
    FRole: UTF8String;
    FSlot: integer;
    FMicDelayMs: integer;
    FEnabled: boolean;
  public
    constructor Create;
    destructor Destroy; override;

    procedure AssignPlayer(const PlayerId, Role: UTF8String; Slot, MicDelayMs: integer;
      const MicrophoneCalibrationId: UTF8String = '');
    procedure Clear;
    procedure SetMicDelayMs(MicDelayMs: integer);

    property Enabled: boolean read FEnabled write FEnabled;
    property PlayerId: UTF8String read FPlayerId;
    property Slot: integer read FSlot;
    property Role: UTF8String read FRole;
    property MicDelayMs: integer read FMicDelayMs;
  end;

  TRemoteInputProcessor = class
  private
    FPlayers: array of TRemotePlayerBuffer;

    function GetPlayerBuffer(PlayerIndex: integer): TRemotePlayerBuffer;
  public
    constructor Create;
    destructor Destroy; override;

    procedure Clear;
    procedure AssignPlayerSlot(PlayerIndex: integer; const PlayerId, Role: UTF8String; Slot, MicDelayMs: integer;
      const MicrophoneCalibrationId: UTF8String = '');
    procedure ClearPlayerSlot(PlayerIndex: integer);
    procedure SetPlayerDelayMs(PlayerIndex, MicDelayMs: integer);
    function HasAssignedPlayer(PlayerIndex: integer): boolean;
    procedure GetAssignedPlayerIds(PlayerIndex: integer; out PlayerId, CalibrationId: UTF8String);
    function AssignedPlayerId(PlayerIndex: integer; ForCalibration: boolean = false): UTF8String;
    function AssignedMicDelayMs(PlayerIndex: integer): integer;

    property PlayerBuffer[PlayerIndex: integer]: TRemotePlayerBuffer read GetPlayerBuffer;
  end;

function RemoteInputProcessor(): TRemoteInputProcessor;

implementation

var
  singleton_RemoteInputProcessor: TRemoteInputProcessor = nil;

function RemoteInputProcessor(): TRemoteInputProcessor;
begin
  if singleton_RemoteInputProcessor = nil then
    singleton_RemoteInputProcessor := TRemoteInputProcessor.Create;

  Result := singleton_RemoteInputProcessor;
end;

{ TRemotePlayerBuffer }

constructor TRemotePlayerBuffer.Create;
begin
  inherited;
  FLock := SDL_CreateMutex();
  FSlot := 0;
  FEnabled := false;
end;

destructor TRemotePlayerBuffer.Destroy;
begin
  Clear;
  if (FLock <> nil) then
    SDL_DestroyMutex(FLock);
  inherited;
end;

procedure TRemotePlayerBuffer.AssignPlayer(const PlayerId, Role: UTF8String; Slot, MicDelayMs: integer;
  const MicrophoneCalibrationId: UTF8String);
begin
  SDL_LockMutex(FLock);
  try
    if (FPlayerId <> PlayerId) or (MicrophoneCalibrationId <> '') then
      FMicrophoneCalibrationId := MicrophoneCalibrationId;
    FPlayerId := PlayerId;
    FRole := Role;
    FSlot := Slot;
    FMicDelayMs := MicDelayMs;
    FEnabled := true;
  finally
    SDL_UnlockMutex(FLock);
  end;
end;

procedure TRemotePlayerBuffer.Clear;
begin
  SDL_LockMutex(FLock);
  try
    FPlayerId := '';
    FMicrophoneCalibrationId := '';
    FRole := '';
    FSlot := 0;
    FMicDelayMs := 0;
    FEnabled := false;
  finally
    SDL_UnlockMutex(FLock);
  end;
end;

procedure TRemotePlayerBuffer.SetMicDelayMs(MicDelayMs: integer);
begin
  SDL_LockMutex(FLock);
  try
    FMicDelayMs := MicDelayMs;
  finally
    SDL_UnlockMutex(FLock);
  end;
end;

constructor TRemoteInputProcessor.Create;
var
  I: integer;
begin
  inherited;
  SetLength(FPlayers, REMOTE_INPUT_MAX_PLAYERS);
  for I := 0 to High(FPlayers) do
    FPlayers[I] := TRemotePlayerBuffer.Create;
end;

destructor TRemoteInputProcessor.Destroy;
var
  I: integer;
begin
  for I := 0 to High(FPlayers) do
    FreeAndNil(FPlayers[I]);
  inherited;
end;

procedure TRemoteInputProcessor.Clear;
var
  I: integer;
begin
  for I := 0 to High(FPlayers) do
    FPlayers[I].Clear;
end;

function TRemoteInputProcessor.GetPlayerBuffer(PlayerIndex: integer): TRemotePlayerBuffer;
begin
  if (PlayerIndex < 0) or (PlayerIndex > High(FPlayers)) then
    Result := nil
  else
    Result := FPlayers[PlayerIndex];
end;

procedure TRemoteInputProcessor.AssignPlayerSlot(PlayerIndex: integer; const PlayerId, Role: UTF8String; Slot, MicDelayMs: integer;
  const MicrophoneCalibrationId: UTF8String);
begin
  if (GetPlayerBuffer(PlayerIndex) <> nil) then
    FPlayers[PlayerIndex].AssignPlayer(PlayerId, Role, Slot, MicDelayMs, MicrophoneCalibrationId);
end;

procedure TRemoteInputProcessor.ClearPlayerSlot(PlayerIndex: integer);
begin
  if (GetPlayerBuffer(PlayerIndex) <> nil) then
    FPlayers[PlayerIndex].Clear;
end;

procedure TRemoteInputProcessor.SetPlayerDelayMs(PlayerIndex, MicDelayMs: integer);
begin
  if (GetPlayerBuffer(PlayerIndex) <> nil) then
    FPlayers[PlayerIndex].SetMicDelayMs(MicDelayMs);
end;

function TRemoteInputProcessor.HasAssignedPlayer(PlayerIndex: integer): boolean;
var
  Buffer: TRemotePlayerBuffer;
begin
  Result := false;
  Buffer := GetPlayerBuffer(PlayerIndex);
  if (Buffer = nil) then
    Exit;

  SDL_LockMutex(Buffer.FLock);
  try
    Result := Buffer.FEnabled and (Buffer.FPlayerId <> '') and
      ((Buffer.FRole = 'singer') or (Buffer.FRole = 'controller'));
  finally
    SDL_UnlockMutex(Buffer.FLock);
  end;
end;

procedure TRemoteInputProcessor.GetAssignedPlayerIds(PlayerIndex: integer;
  out PlayerId, CalibrationId: UTF8String);
var Buffer: TRemotePlayerBuffer;
begin
  PlayerId := '';
  CalibrationId := '';
  Buffer := GetPlayerBuffer(PlayerIndex);
  if Buffer = nil then Exit;
  SDL_LockMutex(Buffer.FLock);
  try
    if Buffer.FEnabled and ((Buffer.FRole = 'singer') or (Buffer.FRole = 'controller')) then
    begin
      PlayerId := Buffer.FPlayerId;
      CalibrationId := Buffer.FMicrophoneCalibrationId;
      if CalibrationId = '' then CalibrationId := PlayerId;
    end;
  finally SDL_UnlockMutex(Buffer.FLock); end;
end;

function TRemoteInputProcessor.AssignedPlayerId(PlayerIndex: integer; ForCalibration: boolean): UTF8String;
var PlayerId, CalibrationId: UTF8String;
begin
  GetAssignedPlayerIds(PlayerIndex, PlayerId, CalibrationId);
  if ForCalibration then Result := CalibrationId
  else Result := PlayerId;
end;

function TRemoteInputProcessor.AssignedMicDelayMs(PlayerIndex: integer): integer;
var Buffer: TRemotePlayerBuffer;
begin
  Result := 0;
  Buffer := GetPlayerBuffer(PlayerIndex);
  if Buffer = nil then Exit;
  SDL_LockMutex(Buffer.FLock);
  try
    if Buffer.FEnabled then
      Result := Buffer.FMicDelayMs;
  finally SDL_UnlockMutex(Buffer.FLock); end;
end;


end.
