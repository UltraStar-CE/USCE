{* UltraStar Deluxe - Karaoke Game
 *
 * In-process hosted relay client and typed game command adapter.
 * Room/control messages and bounded microphone signaling/PCM use the outgoing
 * native WebSocket; queued writes keep backpressure off the game thread.
 *}

unit URemoteBridgeIPC;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes, fpjson,
  SysUtils,
  UPhoneTiming,
  UPartyPhoneIdentity,
  URemoteControl,
  URemoteInput,
  URemoteMicSlots;

type
  TPartyMicRequestStatus = (pmrsUnknown, pmrsPending, pmrsAccepted, pmrsRejected);
  TRemoteBridgeCommandEvent = procedure(PlayerIndex: integer;
    const PlayerId: UTF8String; Command: TRemoteControlCommand;
    CommandId: integer; const ArgsText: UTF8String; ArgsIndex: integer;
    ArgsItemIndex: integer);

  TRemotePartySeatEvent = procedure(Claim: TJSONObject);
  TRemotePartyQuizEvent = procedure(MessageObject: TJSONObject);
  TRemotePartyFormationEvent = procedure(MessageObject: TJSONObject);

  TRemoteBridgePlayer = record
    PlayerId: UTF8String;
    Name: UTF8String;
    Role: UTF8String;
    Slot: integer;
    Connected: boolean;
    Difficulty: integer;
    AvatarId, AvatarFile: UTF8String;
  end;
  TRemoteBridgePlayers = array of TRemoteBridgePlayer;

  TPreparedPitch = record
    ReceivedAt: QWord;
    TargetEndUs, Epoch, EndSample, Hash, Tail: Int64;
    Beat, Count, Gate, Tone, Recoverable, Peak, Rms, ChoirTone: integer;
    Valid, AboveHalf: boolean;
  end;

  TRecoveryWindow = record
    Token, Session, Epoch, TargetEndUs: Int64;
    SentAt: QWord;
    Beat, Count, ThresholdIndex: integer;
    MeasureBoost: boolean;
    Reply: TPreparedPitch;
  end;

  // Main thread only. Keep the final reference private while the phone
  // answers independently. Reserve space in the 64-slot map for lookahead.
  TPendingPitch = record
    Data: TJSONObject;
    Started: QWord;
    Session: Int64;
  end;
  TPitchQueue = record
    Items: array[0..55] of TPendingPitch;
    Head, Used: integer;
  end;

  TRemoteBridgeIPC = class
  private
    FThread: TThread;
    FOnCommand: TRemoteBridgeCommandEvent;
    FOnPartySeat: TRemotePartySeatEvent;
    FOnPartyAudience: TRemotePartyQuizEvent;
    FOnPartyQuiz: TRemotePartyQuizEvent;
    FOnPartyFormation: TRemotePartyFormationEvent;
    FStatusLock: TRTLCriticalSection;
    FConnected: boolean;
    FPhoneMicSlotLimit: integer;
    FPartyQuizSupported, FPartyQuizBuzzerSupported, FPartyAudienceSupported, FPartyCheerSupported: boolean;
    FPartyFormationSupported, FPartyRosterEditSupported: boolean;
    FDisplayCode: UTF8String;
    FStatusSeq: integer;
    FGameStateSeq: integer;
    FCompanionViews: LongInt;
    FProfilesDirty: boolean;
    FPlayers: TRemoteBridgePlayers;
    // Roster snapshots rebuild FPlayers, even when a microphone has not moved.
    FPitchOwners: array[0..MaxPhoneMicSlots-1] of UTF8String;
    FCompare, FRecover: array[0..MaxPhoneMicSlots-1] of boolean;
    // Level readings and timing probes use negative slots. Opening-line
    // rechecks have their own slots beyond the rolling chart history.
    FRecovery: array[0..MaxPhoneMicSlots-1, -192..RecoveryBeatSlots+OpeningBeatSlots-1] of TRecoveryWindow;
    FLatestProbe, FRecent: array[0..MaxPhoneMicSlots-1] of TPreparedPitch;
    FNextRecovery: Int64;
    FPrepared: array[0..MaxPhoneMicSlots-1, 0..63] of TPreparedPitch;
    FPreparedNext: array[0..MaxPhoneMicSlots-1] of integer;
    FPitchSession: array[0..MaxPhoneMicSlots-1] of Int64;
    FPitchQueue: array[0..MaxPhoneMicSlots-1] of TPitchQueue;
    FPitchDebugSeq: array[0..MaxPhoneMicSlots-1] of Int64;
    // Last raw phone settings per slot, read only by the UI thread.
    FAppliedProfiles: TRemoteBridgePlayers;
    FLastInputState: string;
    FLastInputTick: QWord;
    FPartyInputStatusSeq: integer;
    FPartyMicRequestNumber: QWord;
    FPartyMicRequestId: UTF8String;
    FPartyMicRequestStatus: TPartyMicRequestStatus;
    function PitchMatches(PlayerIndex: integer; Data: TJSONObject; out Session: Int64; out ReceivedAt: QWord): boolean;
    procedure FinishPitchQueues(Discard: boolean);
    procedure PollPitchLink(Index: integer);
    function DeliverPitch(Index: integer; Data: TJSONObject): boolean;
    procedure AcceptPreparedPitch(Data: TJSONObject);
    procedure SetPitchDebug(PlayerIndex: integer; const Owner: UTF8String; Enabled, Compare, Recover: boolean);
    procedure AcceptPartyMicAck(const RequestId: UTF8String; Accepted: boolean);
    procedure ClearRoomStatus;
    procedure SetRoomStatus(Connected: boolean; const DisplayCode: UTF8String;
      AdvertisedMicSlots: integer = LegacyPhoneMicSlots);
    procedure SetPartyAudienceSupported(Supported, Cheer: boolean);
    procedure SetPartyQuizSupported(Supported, Buzzer: boolean);
    procedure SetPartyFormationSupported(Supported, RosterEdit: boolean);
    procedure ClearPlayers;
    procedure UpsertPlayer(const PlayerId, Name, Role: UTF8String; Slot, Difficulty: integer;
      const AvatarId, AvatarFile: UTF8String);
    procedure SetPlayerConnected(const PlayerId: UTF8String; Connected: boolean);
    procedure RemovePlayer(const PlayerId: UTF8String);
    function BuildPlayersJson(out ControllerPlayerId: UTF8String): string;
  public
    constructor Create;
    destructor Destroy; override;

    procedure Start;
    procedure Stop;
    procedure UpdateCompanionViews;
    procedure RefreshRemoteInputs(RefreshProfiles: boolean = false);
    procedure SendAck(const PlayerId: UTF8String; CommandId: integer;
      Accepted: boolean; const Reason: UTF8String; GameStateSeq: integer);
    procedure SendSongStarted(SongSeq: integer; SongId: integer; MediaStartUs: int64;
      DurationUs: int64; const Title, Artist: UTF8String);
    procedure SendSongPaused(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    procedure SendSongResumed(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    procedure SendSongEnded(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    procedure SendPlayerAssigned(const PlayerId, Role: UTF8String; Slot: integer);
    procedure SendJsonMessage(const JsonMessage: string);
    function PitchDebugOwner(PlayerIndex: integer): UTF8String;
    function RecentPitch(Index: integer; const Owner: UTF8String; out Decision: TPreparedPitch;
      EndUs: Int64 = 0; ProbeAgeMs: integer = 0): boolean;
    function CanRecoverPitch(Index: integer; const Owner: UTF8String; PrimaryOnly: boolean = false): boolean;
    function RecoverPitch(Index, Beat, Count: integer; const Owner: UTF8String;
      Epoch, TargetEndUs: Int64; MeasureBoost: boolean; out Decision: TPreparedPitch;
      OpeningIndex: integer = -1): boolean;
    function PitchResultsPending(PlayerIndex: integer): boolean;
    procedure FlushPitchResults(PlayerIndex: integer; FinalizeLine: boolean = false; Discard: boolean = false);
    function SendPitchResult(PlayerIndex: integer; const Owner: UTF8String; Data: TJSONObject; Preview: boolean = false): boolean;
    function PartyMicOwners(out Owners: TPartyMicOwners): boolean;
    function PhoneMicSlotLimit: integer;
    function PartyAudienceSupported: boolean;
    function PartyCheerSupported: boolean;
    function HasPartyClientsForAudience: boolean;
    function PartyQuizSupported(RequireBuzzer: boolean = false): boolean;
    function PartyFormationSupported: boolean;
    function PartyRosterEditSupported: boolean;
    function PartyFormationPlayers(out Players: TRemoteBridgePlayers): boolean;
    procedure PublishPartyMicInputs(SingerCount: integer; const LocalCounts: array of integer;
      const PhoneOwners: TPartyMicOwners);
    function RequestPartyMicAssignment(const Assignments: TPartyMicAssignments): UTF8String;
    function PartyMicRequestStatus(const RequestId: UTF8String): TPartyMicRequestStatus;
    function SendGameState(const State: UTF8String; SongSeq: integer;
      PlaylistSize: integer): integer;
    procedure GetRoomStatus(out Connected: boolean; out DisplayCode: UTF8String;
      out StatusSeq: integer; out ConnectedPlayers: integer);

    property OnPartySeat: TRemotePartySeatEvent read FOnPartySeat write FOnPartySeat;
    property OnPartyAudience: TRemotePartyQuizEvent read FOnPartyAudience write FOnPartyAudience;
    property OnPartyQuiz: TRemotePartyQuizEvent read FOnPartyQuiz write FOnPartyQuiz;
    property OnPartyFormation: TRemotePartyFormationEvent read FOnPartyFormation write FOnPartyFormation;
    property OnCommand: TRemoteBridgeCommandEvent read FOnCommand write FOnCommand;
    property GameStateSeq: integer read FGameStateSeq;
  end;

function RemoteBridgeIPC(): TRemoteBridgeIPC;
function RemoteJsonEscape(const Value: UTF8String): string;
function NativeRelayRequested: boolean;
function RemoteScoringClockFields: string;
function RemoteAudioSourceField: string;

implementation

uses
  UPhoneAudio,
  URemoteRelaySession,
  URemoteRelayProtocol,
  UConfig,
  UMusic,
  jsonparser,
  ULog,
  UIni,
  UAvatars,
  UGraphic,
  URecord,
  USong,
  UDisplay,
  UInputSource,
  UThemes,
  UCommon,
  UParty,
  UNote;

type
  TRemoteBridgeIPCThread = class(TThread)
  private
    FOwner: TRemoteBridgeIPC;
    FQueueLock: TRTLCriticalSection;
    FSendQueue: TStringList;
    FSendQueueBytes: int64;
    FServerUrl: string;
    FNativeRelay: TRemoteRelaySession;
    FNativeProtocol: TRemoteRelayProtocol;

    procedure ExecuteNative;
    procedure FlushNativeWrites;
    function SendNativeMessage(Message: TJSONObject): boolean;
    procedure HandleMessage(Obj: TJSONObject);
    procedure HandlePlayerAssigned(Obj: TJSONObject; FromSnapshot: boolean = false);
    procedure HandlePlayersSnapshot(Obj: TJSONObject);
    procedure HandleSettingsUpdate(Obj: TJSONObject);
    procedure HandlePlayerDisconnected(Obj: TJSONObject);
    procedure HandlePlayerLeft(Obj: TJSONObject);
    procedure HandleControlCommand(Obj: TJSONObject);
    procedure SendAck(const PlayerId: UTF8String; CommandId: integer;
      Accepted: boolean; const Reason: UTF8String; GameStateSeq: integer);
    procedure SendSongStarted(SongSeq: integer; SongId: integer; MediaStartUs: int64;
      DurationUs: int64; const Title, Artist: UTF8String);
    procedure SendPlayerAssigned(const PlayerId, Role: UTF8String; Slot: integer);
    procedure SendGameState(Seq: integer; const State: UTF8String;
      SongSeq: integer; PlaylistSize: integer; const PlayersJson: string;
      const ControllerPlayerId: UTF8String; PartyActive: boolean);
    procedure SendSongEvent(const EventType: string; SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    procedure SendSongPaused(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    procedure SendSongResumed(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    procedure SendSongEnded(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
    function SendLine(const Line: string; Diagnostic: boolean = false): boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(Owner: TRemoteBridgeIPC);
    destructor Destroy; override;
  end;

var
  singleton_RemoteBridgeIPC: TRemoteBridgeIPC = nil;

function NativeRelayRequested: boolean;
begin
  // The relay runs inside the game; no local Node process is required.
  Result := true;
end;

function RemoteScoringClockFields: string;
begin
  Result := '';
  if NativeRelayRequested and Assigned(LyricsState) and (LyricsState.FrameHostUs > 0) then
    Result := ',"hostStateUs":' + IntToStr(LyricsState.FrameHostUs) +
      ',"scoringSongTimeUs":' + IntToStr(Round(LyricsState.FrameTime * 1000000));
end;

function RemoteBridgeIPC(): TRemoteBridgeIPC;
begin
  if singleton_RemoteBridgeIPC = nil then
    singleton_RemoteBridgeIPC := TRemoteBridgeIPC.Create;

  Result := singleton_RemoteBridgeIPC;
end;

function JsonGetString(Obj: TJSONObject; const Name, Default: string): string;
var
  Data: TJSONData;
begin
  Result := Default;
  Data := Obj.Find(Name);
  if (Data <> nil) and (Data.JSONType = jtString) then
    Result := Data.AsString;
end;

function JsonGetInt(Obj: TJSONObject; const Name: string; Default: integer): integer;
var
  Data: TJSONData;
begin
  Result := Default;
  Data := Obj.Find(Name);
  if (Data <> nil) and (Data.JSONType <> jtNull) then
  begin
    try
      Result := Data.AsInteger;
    except
      Result := Default;
    end;
  end;
end;

function JsonGetInt64(Obj: TJSONObject; const Name: string; Default: int64): int64;
var
  Data: TJSONData;
begin
  Result := Default;
  Data := Obj.Find(Name);
  if (Data <> nil) and (Data.JSONType <> jtNull) then
  begin
    try
      Result := Data.AsInt64;
    except
      Result := Default;
    end;
  end;
end;

function JsonGetFloat(Obj: TJSONObject; const Name: string; Default: double): double;
var
  Data: TJSONData;
begin
  Result := Default;
  Data := Obj.Find(Name);
  if (Data <> nil) and (Data.JSONType <> jtNull) then
  begin
    try
      Result := Data.AsFloat;
    except
      Result := Default;
    end;
  end;
end;

function JsonGetBool(Obj: TJSONObject; const Name: string; Default: boolean): boolean;
var
  Data: TJSONData;
begin
  Result := Default;
  Data := Obj.Find(Name);
  if (Data <> nil) and (Data.JSONType <> jtNull) then
  begin
    try
      Result := Data.AsBoolean;
    except
      Result := Default;
    end;
  end;
end;

function JsonArrayGetInt(Arr: TJSONArray; Index: integer; Default: integer): integer;
begin
  Result := Default;
  if (Arr = nil) or (Index < 0) or (Index >= Arr.Count) or
     (Arr.Items[Index].JSONType = jtNull) then
    Exit;
  try
    Result := Arr.Items[Index].AsInteger;
  except
    Result := Default;
  end;
end;

function JsonArrayGetInt64(Arr: TJSONArray; Index: integer; Default: int64): int64;
begin
  Result := Default;
  if (Arr = nil) or (Index < 0) or (Index >= Arr.Count) or
     (Arr.Items[Index].JSONType = jtNull) then
    Exit;
  try
    Result := Arr.Items[Index].AsInt64;
  except
    Result := Default;
  end;
end;

function JsonFindArray(Obj: TJSONObject; const Name: string): TJSONArray;
var
  Data: TJSONData;
begin
  Result := nil;
  Data := Obj.Find(Name);
  if (Data <> nil) and (Data.JSONType = jtArray) then
    Result := TJSONArray(Data);
end;

function SlotToPlayerIndex(Slot: integer): integer;
begin
  Result := Slot - 1;
end;

function RemoteJsonEscape(const Value: UTF8String): string;
var
  I: integer;
  Text: UnicodeString;
begin
  Text := UTF8Decode(Value);
  Result := '';
  for I := 1 to Length(Text) do
    case Text[I] of
      '\': Result := Result + '\\';
      '"': Result := Result + '\"';
      #32..#33, #35..#91, #93..#126: Result := Result + AnsiChar(Text[I]);
      else Result := Result + '\u' + IntToHex(Ord(Text[I]), 4);
    end;
end;

function JsonEscape(const Value: UTF8String): string;
begin
  Result := RemoteJsonEscape(Value);
end;

{ TRemoteBridgeIPC }

constructor TRemoteBridgeIPC.Create;
begin
  inherited;
  InitCriticalSection(FStatusLock);
end;

destructor TRemoteBridgeIPC.Destroy;
begin
  Stop;
  DoneCriticalSection(FStatusLock);
  inherited;
end;

procedure TRemoteBridgeIPC.ClearRoomStatus;
begin
  ClearPlayers;
  SetRoomStatus(false, '');
end;

procedure TRemoteBridgeIPC.SetPitchDebug(PlayerIndex: integer; const Owner: UTF8String; Enabled, Compare, Recover: boolean);
begin
  if (PlayerIndex < 0) or (PlayerIndex > High(FPitchOwners)) or (Owner = '') then Exit;
  EnterCriticalSection(FStatusLock);
  try
    Inc(FPitchSession[PlayerIndex]);
    FRecent[PlayerIndex] := Default(TPreparedPitch);
    FLatestProbe[PlayerIndex] := Default(TPreparedPitch);
    FillChar(FPrepared[PlayerIndex], SizeOf(FPrepared[PlayerIndex]), 0);
    if Enabled then
    begin
      FPitchOwners[PlayerIndex] := '';
      if FConnected and PhoneAudio.SupportsPitchCursor and
         (RemoteInputProcessor.AssignedPlayerId(PlayerIndex) = Owner) then
      begin
        FPitchOwners[PlayerIndex] := Owner;
        FCompare[PlayerIndex] := Compare;
        FRecover[PlayerIndex] := Recover;
      end;
    end
    else if FPitchOwners[PlayerIndex] = Owner then
      FPitchOwners[PlayerIndex] := '';
  finally LeaveCriticalSection(FStatusLock); end;
end;

function TRemoteBridgeIPC.PitchDebugOwner(PlayerIndex: integer): UTF8String;
begin
  Result := '';
  if (PlayerIndex < 0) or (PlayerIndex > High(FPitchOwners)) then Exit;
  // A concurrent reply must not look like the player disconnected.
  // This lock protects the status snapshot, never the transport.
  EnterCriticalSection(FStatusLock);
  try
    if FConnected and FCompare[PlayerIndex] and (FPitchOwners[PlayerIndex] <> '') and
       (RemoteInputProcessor.AssignedPlayerId(PlayerIndex) = FPitchOwners[PlayerIndex]) then
      Result := FPitchOwners[PlayerIndex];
  finally LeaveCriticalSection(FStatusLock); end;
end;

function TRemoteBridgeIPC.CanRecoverPitch(Index: integer; const Owner: UTF8String; PrimaryOnly: boolean): boolean;
begin
  if (Index < 0) or (Index > High(FRecovery)) or (Owner = '') then Exit(false);
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FRecover[Index] and (FPitchOwners[Index] = Owner) and
      (not PrimaryOnly or not FCompare[Index]);
  finally LeaveCriticalSection(FStatusLock); end;
end;

function TRemoteBridgeIPC.RecentPitch(Index: integer; const Owner: UTF8String;
  out Decision: TPreparedPitch; EndUs: Int64; ProbeAgeMs: integer): boolean;
var
  I: integer;
begin
  Result := false;
  if (Index < 0) or (Index > High(FRecent)) or (Owner = '') then Exit;
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected or (FPitchOwners[Index] <> Owner) or
       (RemoteInputProcessor.AssignedPlayerId(Index) <> Owner) then Exit;
    // A delayed alignment reply can establish capture identity without
    // presenting a stale pitch on the live microphone meter.
    if ProbeAgeMs > 0 then
    begin
      Decision := FLatestProbe[Index];
      Exit((Decision.ReceivedAt <> 0) and (Decision.Epoch <> 0) and
        (Decision.TargetEndUs >= (Int64(GetTickCount64) - ProbeAgeMs) * 1000));
    end;
    Decision := FRecent[Index];
    if (Decision.ReceivedAt = 0) or (Decision.TargetEndUs < Int64(GetTickCount64)*1000 - 300000) then Exit;
    if EndUs = 0 then Exit(true);
    for I := -192 to -129 do
      with FRecovery[Index,I] do
        if (Session = FPitchSession[Index]) and (Reply.ReceivedAt <> 0) and
           (Reply.Epoch = Decision.Epoch) and
           (Abs(Reply.TargetEndUs-EndUs) < Abs(Decision.TargetEndUs-EndUs)) then Decision := Reply;
    Result := Abs(Decision.TargetEndUs-EndUs) <= 25000;
  finally LeaveCriticalSection(FStatusLock); end;
end;

function TRemoteBridgeIPC.RecoverPitch(Index, Beat, Count: integer; const Owner: UTF8String;
  Epoch, TargetEndUs: Int64; MeasureBoost: boolean; out Decision: TPreparedPitch;
  OpeningIndex: integer): boolean;
var
  Request: TJSONObject;
  W: ^TRecoveryWindow;
  Token, EndUs: Int64;
  NowMs: QWord;
begin
  Result := false;
  if (Index < 0) or (Index > High(FRecovery)) or (Beat < -192) or
     (Owner = '') or ((Epoch = 0) and (Beat >= 0)) or (FThread = nil) then Exit;
  NowMs := GetTickCount64;
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected or not FRecover[Index] or (FPitchOwners[Index] <> Owner) or
       (RemoteInputProcessor.AssignedPlayerId(Index) <> Owner) then Exit;
    if Beat < 0 then W := @FRecovery[Index, Beat]
    else if OpeningIndex >= OpeningBeatSlots then Exit
    else if OpeningIndex >= 0 then W := @FRecovery[Index, RecoveryBeatSlots + OpeningIndex]
    else W := @FRecovery[Index, Beat mod RecoveryBeatSlots];
    // Freeze the first requested sample boundary across frame-clock jitter.
    // A seek, new capture, adjusted calibration or changed detector starts over.
    if (W^.Session <> FPitchSession[Index]) or (W^.Beat <> Beat) or
       (W^.Epoch <> Epoch) or (Abs(W^.TargetEndUs - TargetEndUs) > 4000) or
       (W^.Count <> Count) or (W^.MeasureBoost <> MeasureBoost) or
       (W^.ThresholdIndex <> Ini.ThresholdIndex) then
    begin
      Inc(FNextRecovery);
      W^.Token := FNextRecovery;
      W^.Session := FPitchSession[Index];
      W^.Epoch := Epoch;
      W^.Beat := Beat;
      W^.Count := Count;
      W^.TargetEndUs := TargetEndUs;
      W^.MeasureBoost := MeasureBoost;
      W^.ThresholdIndex := Ini.ThresholdIndex;
      W^.SentAt := 0;
      W^.Reply := Default(TPreparedPitch);
    end;
    if W^.Reply.ReceivedAt <> 0 then
    begin
      Decision := W^.Reply;
      Exit(true);
    end;
    if (W^.SentAt <> 0) and (NowMs < W^.SentAt + 300) then Exit;
    W^.SentAt := NowMs;
    EndUs := W^.TargetEndUs;
    Token := W^.Token;
  finally LeaveCriticalSection(FStatusLock); end;
  Request := TJSONObject.Create(['type','audio.pitch.window','playerId',string(Owner),
    'slot',Index+1,'beat',Beat,'count',Count,'threshold',IThresholdVals[Ini.ThresholdIndex],
    'measureBoost',MeasureBoost,'targetEndUs',EndUs,'recovery',Token]);
  try
    if not DeliverPitch(Index, Request) then
    begin
      // Only throttle requests which were actually queued.
      EnterCriticalSection(FStatusLock);
      try
        if (W^.Session = FPitchSession[Index]) and (W^.Token = Token) and
           (W^.SentAt = NowMs) then W^.SentAt := 0;
      finally LeaveCriticalSection(FStatusLock); end;
    end;
  finally Request.Free; end;
end;

procedure TRemoteBridgeIPC.AcceptPreparedPitch(Data: TJSONObject);
var Index, I: integer;
    Token: Int64;
    Owner: UTF8String;
    Reply: TPreparedPitch;
    W: ^TRecoveryWindow;
begin
  Index := JsonGetInt(Data, 'slot', 0) - 1;
  Owner := UTF8String(JsonGetString(Data, 'playerId', ''));
  if (Owner = '') or (Index < 0) or (Index > High(FPitchOwners)) then Exit;
  Reply.Beat := JsonGetInt(Data, 'beat', -1);
  Reply.Count := JsonGetInt(Data, 'count', 0);
  Reply.TargetEndUs := JsonGetInt64(Data, 'targetEndUs', 0);
  Reply.Epoch := JsonGetInt64(Data, 'captureEpoch', 0);
  Reply.EndSample := JsonGetInt64(Data, 'endSample', -1);
  Reply.Hash := JsonGetInt64(Data, 'hash', -1);
  Reply.Tail := JsonGetInt64(Data, 'tail', -1);
  Reply.Gate := JsonGetInt(Data, 'gate', -1);
  Reply.Tone := JsonGetInt(Data, 'toneAbs', -2);
  Reply.Recoverable := JsonGetInt(Data, 'recoverableTone', -2);
  Reply.Peak := JsonGetInt(Data, 'peak', -1);
  Reply.Rms := JsonGetInt(Data, 'rms', 0);
  Reply.ChoirTone := JsonGetInt(Data, 'choirTone', -1);
  Reply.Valid := JsonGetBool(Data, 'valid', false);
  Reply.AboveHalf := JsonGetBool(Data, 'aboveHalf', false);
  EnterCriticalSection(FStatusLock);
  try
    Reply.ReceivedAt := GetTickCount64;
    if FConnected and (FPitchOwners[Index] = Owner) and
       (RemoteInputProcessor.AssignedPlayerId(Index) = Owner) then
    begin
      if Data.IndexOfName('recovery') >= 0 then
      begin
        if not FRecover[Index] or (Reply.Beat < -192) or (Reply.Valid <> (Reply.Tone >= 0)) then Exit;
        Token := JsonGetInt64(Data,'recovery',0);
        if Token <= 0 then Exit;
        if Reply.Beat < 0 then W := @FRecovery[Index, Reply.Beat]
        else
        begin
          W := @FRecovery[Index, Reply.Beat mod RecoveryBeatSlots];
          if W^.Token <> Token then
            for I := RecoveryBeatSlots to High(FRecovery[Index]) do
              if FRecovery[Index,I].Token = Token then
              begin
                W := @FRecovery[Index,I];
                Break;
              end;
        end;
        if (W^.Session = FPitchSession[Index]) and (W^.Token = Token) and
           ((W^.Epoch = Reply.Epoch) or (Reply.Beat < 0)) and (W^.TargetEndUs = Reply.TargetEndUs) and
           (W^.Beat = Reply.Beat) and (W^.Count = Reply.Count) and (W^.Reply.ReceivedAt = 0) then
        begin
          W^.Reply := Reply;
          if (Reply.Beat < 0) and (Reply.Epoch <> 0) and
             (Reply.TargetEndUs > FLatestProbe[Index].TargetEndUs) then
            FLatestProbe[Index] := Reply;
          if (Reply.Beat < -128) and (Reply.TargetEndUs > FRecent[Index].TargetEndUs) then
            FRecent[Index] := Reply;
        end;
        Exit;
      end;
      // Rechecks of the same beat and snapped previews can both be in
      // flight. Keep each decision until the bounded history turns over.
      FPrepared[Index, FPreparedNext[Index]] := Reply;
      FPreparedNext[Index] := (FPreparedNext[Index] + 1) mod Length(FPrepared[Index]);
    end;
  finally LeaveCriticalSection(FStatusLock); end;
end;

function TRemoteBridgeIPC.PitchMatches(PlayerIndex: integer; Data: TJSONObject; out Session: Int64; out ReceivedAt: QWord): boolean;
var Prepared: TPreparedPitch;
    Beat, I, Count: integer;
    EndSample, Epoch: Int64;
    Owner: UTF8String;
begin
  Session := -1;
  ReceivedAt := 0;
  Beat := Data.Get('beat', -1);
  Count := Data.Get('count', 0);
  EndSample := JsonGetInt64(Data, 'endSample', -1);
  Epoch := JsonGetInt64(Data, 'captureEpoch', -1);
  Owner := UTF8String(Data.Get('playerId', ''));
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected or (FPitchOwners[PlayerIndex] <> Owner) or
       (RemoteInputProcessor.AssignedPlayerId(PlayerIndex) <> Owner) then Exit(false);
    Session := FPitchSession[PlayerIndex];
    Prepared := Default(TPreparedPitch);
    for I := Low(FPrepared[PlayerIndex]) to High(FPrepared[PlayerIndex]) do
      if (FPrepared[PlayerIndex, I].Beat = Beat) and
         (FPrepared[PlayerIndex, I].EndSample = EndSample) and
         (FPrepared[PlayerIndex, I].Epoch = Epoch) and
         (FPrepared[PlayerIndex, I].Count = Count) and
         ((Prepared.ReceivedAt = 0) or (FPrepared[PlayerIndex, I].ReceivedAt < Prepared.ReceivedAt)) then
        Prepared := FPrepared[PlayerIndex, I];
  finally LeaveCriticalSection(FStatusLock); end;
  ReceivedAt := Prepared.ReceivedAt;
  Result := (Prepared.TargetEndUs > 0) and (Prepared.Beat = Beat) and
    (Prepared.Count = Count) and
    (Abs(Prepared.TargetEndUs - JsonGetInt64(Data, 'targetEndUs', 0)) <= 20000) and
    (Prepared.Epoch = Epoch) and (Prepared.EndSample = EndSample) and
    (Prepared.Hash = JsonGetInt64(Data, 'hash', -1)) and
    (Prepared.Tail = JsonGetInt64(Data, 'tail', -1)) and
    (Prepared.Gate = Data.Get('gate', -1)) and (Prepared.Peak = Data.Get('peak', -1)) and
    (Prepared.Tone = Data.Get('toneAbs', -2)) and (Prepared.Valid = Data.Get('valid', false)) and
    (Prepared.AboveHalf = Data.Get('aboveHalf', false)) and
    (Prepared.Recoverable = Data.Get('recoverableTone', -2));
end;

function TRemoteBridgeIPC.PitchResultsPending(PlayerIndex: integer): boolean;
begin
  Result := (PlayerIndex >= 0) and (PlayerIndex <= High(FPitchQueue)) and
    (FPitchQueue[PlayerIndex].Used > 0);
end;

function TRemoteBridgeIPC.DeliverPitch(Index: integer; Data: TJSONObject): boolean;
var Session: Int64;
    Text: UTF8String;
begin
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected or (FPitchOwners[Index] <> UTF8String(Data.Get('playerId', ''))) then Exit(false);
    Session := FPitchSession[Index];
  finally LeaveCriticalSection(FStatusLock); end;
  Text := UTF8String(Data.AsJSON);
  Result := PhoneAudio.SendPitch(Index, Session, Text) or
    TRemoteBridgeIPCThread(FThread).SendLine(string(Text) + #10, Data.IndexOfName('recovery') < 0);
end;

procedure TRemoteBridgeIPC.PollPitchLink(Index: integer);
var I, J: integer;
    Text: UTF8String;
    Session, Token: Int64;
    Data: TJSONObject;
begin
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected or (FPitchOwners[Index] = '') then Exit;
    Session := FPitchSession[Index];
  finally LeaveCriticalSection(FStatusLock); end;
  for I := 1 to 64 do
  begin
    Text := PhoneAudio.PitchEvent(Index, Session);
    if Text = '' then Break;
    Data := TJSONObject(GetJSON(string(Text)));
    try
      if Data.Get('slot', 0) <> Index + 1 then Continue;
      EnterCriticalSection(FStatusLock);
      try
        if (Session <> FPitchSession[Index]) or
           (FPitchOwners[Index] <> UTF8String(Data.Get('playerId', ''))) then Exit;
      finally LeaveCriticalSection(FStatusLock); end;
      if Data.Get('type', '') = 'audio.pitch.prepared' then AcceptPreparedPitch(Data)
      else if (Data.Get('type', '') = 'audio.pitch.window') or
              (Data.Get('type', '') = 'audio.pitch.result') then
      begin
        if TRemoteBridgeIPCThread(FThread).SendLine(string(Text) + #10,
             Data.IndexOfName('recovery') < 0) then Continue;
        // A window returned by the native link could not be queued on the
        // relay either. Let its next request retry without the 300 ms delay.
        Token := JsonGetInt64(Data, 'recovery', 0);
        if (Token <= 0) or (Data.Get('type', '') <> 'audio.pitch.window') then Continue;
        EnterCriticalSection(FStatusLock);
        try
          if Session <> FPitchSession[Index] then Exit;
          for J := Low(FRecovery[Index]) to High(FRecovery[Index]) do
            if (FRecovery[Index,J].Session = Session) and (FRecovery[Index,J].Token = Token) then
            begin
              FRecovery[Index,J].SentAt := 0;
              Break;
            end;
        finally LeaveCriticalSection(FStatusLock); end;
      end;
    finally Data.Free; end;
  end;
end;

procedure TRemoteBridgeIPC.FlushPitchResults(PlayerIndex: integer; FinalizeLine, Discard: boolean);
var Session: Int64;
    Match: boolean;
    Expired: boolean;
    ReceivedAt, IdleDeadline: QWord;
    Data: TJSONObject;
begin
  if (PlayerIndex < 0) or (PlayerIndex > High(FPitchQueue)) then Exit;
  if not Discard and (FThread <> nil) then PollPitchLink(PlayerIndex);
  with FPitchQueue[PlayerIndex] do
    while Used > 0 do
    begin
      Data := Items[Head].Data;
      if not Discard and (FThread <> nil) then
      begin
        Match := PitchMatches(PlayerIndex, Data, Session, ReceivedAt);
        // A reply for an early beat is useful until this player's line
        // closes. Expire an idle queue after one second. NewNote forces
        // finalization at the line deadline even if new beats keep arriving.
        IdleDeadline := Items[(Head + Used - 1) mod Length(Items)].Started + PhoneCaptureDeadlineMarginMs;
        Expired := GetTickCount64 >= IdleDeadline;
        if (Session < 0) and not FinalizeLine and not Expired then Exit;
        if Session = Items[Head].Session then
        begin
          if not Data.Get('preparedMatch', false) then
          begin
            if not Match and not FinalizeLine and not Expired then Exit;
            if Match and (ReceivedAt <= IdleDeadline) then
            begin
              Data.Add('preparedMatch', true);
              if ReceivedAt < Items[Head].Started then ReceivedAt := Items[Head].Started;
              Data.Add('replyWaitMs', Int64(ReceivedAt - Items[Head].Started));
            end;
          end;
          // A burst of rechecks may briefly fill the diagnostic queue.
          // Retry in order next frame, without extending line completion.
          if not DeliverPitch(PlayerIndex, Data) and
             not FinalizeLine and not Expired then Exit;
        end;
      end;
      FreeAndNil(Items[Head].Data);
      Head := (Head + 1) mod Length(Items);
      Dec(Used);
    end;
end;

procedure TRemoteBridgeIPC.FinishPitchQueues(Discard: boolean);
var I: integer;
begin
  for I := Low(FPitchQueue) to High(FPitchQueue) do FlushPitchResults(I, true, Discard);
end;

function TRemoteBridgeIPC.SendPitchResult(PlayerIndex: integer; const Owner: UTF8String; Data: TJSONObject; Preview: boolean): boolean;
var Session: Int64;
    Match, Timed: boolean;
    Started, ReceivedAt: QWord;
    Request: TJSONObject;
    Tail: integer;
begin
  if (Owner = '') or (FThread = nil) or (PitchDebugOwner(PlayerIndex) <> Owner) then Exit(false);
  Data.Add('playerId', string(Owner));
  Data.Add('slot', PlayerIndex + 1);
  if Preview then Data.Add('type', 'audio.pitch.window')
  else
  begin
    Timed := Data.Get('timed', false) and (JsonGetInt64(Data, 'captureEpoch', 0) > 0);
    // Keep references ordered even during catch-up, FIFO recovery and rechecks.
    with FPitchQueue[PlayerIndex] do
    begin
      FlushPitchResults(PlayerIndex, not Timed or (Used = Length(Items)));
      Inc(FPitchDebugSeq[PlayerIndex]);
      Data.Add('type', 'audio.pitch.result');
      Data.Add('seq', FPitchDebugSeq[PlayerIndex]);
      if Timed then
      begin
        Started := GetTickCount64;
        Match := PitchMatches(PlayerIndex, Data, Session, ReceivedAt);
        if Match then Data.Add('preparedMatch', true)
        else if Session >= 0 then
        begin
          // The offset or window size may have changed since lookahead.
          // Ask only for the final coordinates, never the expected answer.
          Request := TJSONObject.Create(['beat', Data.Get('beat', -1), 'count', Data.Get('count', 0),
            'measureBoost', Data.Get('measureBoost', false), 'threshold', Data.Get('threshold', 0.0),
            'targetEndUs', JsonGetInt64(Data, 'targetEndUs', 0), 'snapped', Data.Get('snapped', false)]);
          try SendPitchResult(PlayerIndex, Owner, Request, true);
          finally Request.Free; end;
        end;
        if Session >= 0 then
        begin
          Tail := (Head + Used) mod Length(Items);
          Items[Tail].Data := TJSONObject(Data.Clone);
          Items[Tail].Started := Started;
          Items[Tail].Session := Session;
          Inc(Used);
          if Match and (Used = 1) then FlushPitchResults(PlayerIndex, false);
          Exit(true);
        end;
      end;
    end;
  end;
  Result := DeliverPitch(PlayerIndex, Data);
end;

procedure TRemoteBridgeIPC.SetRoomStatus(Connected: boolean; const DisplayCode: UTF8String;
  AdvertisedMicSlots: integer);
var
  SlotLimit, I: integer;
begin
  SlotLimit := LegacyPhoneMicSlots;
  if Connected and (AdvertisedMicSlots = MaxPhoneMicSlots) then SlotLimit := MaxPhoneMicSlots;
  EnterCriticalSection(FStatusLock);
  try
    if (FConnected <> Connected) or (FDisplayCode <> DisplayCode) or
       (FPhoneMicSlotLimit <> SlotLimit) then
    begin
      FConnected := Connected;
      FDisplayCode := DisplayCode;
      FPhoneMicSlotLimit := SlotLimit;
      for I := Low(FPitchOwners) to High(FPitchOwners) do
      begin
        Inc(FPitchSession[I]);
        FPitchOwners[I] := '';
      end;
      FPartyAudienceSupported := false;
      FPartyCheerSupported := false;
      FPartyQuizSupported := false;
      FPartyQuizBuzzerSupported := false;
      FPartyFormationSupported := false;
      FPartyRosterEditSupported := false;
      FPartyMicRequestId := '';
      FPartyMicRequestStatus := pmrsUnknown;
      Inc(FStatusSeq);
    end;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PhoneMicSlotLimit: integer;
begin
  EnterCriticalSection(FStatusLock);
  try
    if FConnected then Result := FPhoneMicSlotLimit
    else Result := LegacyPhoneMicSlots;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.SetPartyAudienceSupported(Supported, Cheer: boolean);
begin
  EnterCriticalSection(FStatusLock);
  try
    FPartyAudienceSupported := FConnected and Supported;
    FPartyCheerSupported := FPartyAudienceSupported and Cheer;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.HasPartyClientsForAudience: boolean;
var
  Player: TRemoteBridgePlayer;
begin
  EnterCriticalSection(FStatusLock);
  try
    if FConnected and FPartyAudienceSupported then
      for Player in FPlayers do
        if Player.Connected then Exit(true);
    Result := false;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PartyCheerSupported: boolean;
begin
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FPartyCheerSupported;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PartyAudienceSupported: boolean;
begin
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FPartyAudienceSupported;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.SetPartyQuizSupported(Supported, Buzzer: boolean);
begin
  EnterCriticalSection(FStatusLock);
  try
    FPartyQuizSupported := FConnected and Supported;
    FPartyQuizBuzzerSupported := FConnected and Buzzer;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.SetPartyFormationSupported(Supported, RosterEdit: boolean);
begin
  EnterCriticalSection(FStatusLock);
  try
    FPartyFormationSupported := FConnected and Supported;
    FPartyRosterEditSupported := FPartyFormationSupported and RosterEdit;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PartyFormationSupported: boolean;
begin
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FPartyFormationSupported;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PartyRosterEditSupported: boolean;
begin
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FPartyRosterEditSupported;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PartyFormationPlayers(out Players: TRemoteBridgePlayers): boolean;
begin
  Players := nil;
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FPartyFormationSupported;
    if Result then Players := Copy(FPlayers);
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.PartyQuizSupported(RequireBuzzer: boolean): boolean;
begin
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected and FPartyQuizSupported and
      (not RequireBuzzer or FPartyQuizBuzzerSupported);
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.GetRoomStatus(out Connected: boolean;
  out DisplayCode: UTF8String; out StatusSeq: integer; out ConnectedPlayers: integer);
var
  I: integer;
begin
  EnterCriticalSection(FStatusLock);
  try
    Connected := FConnected;
    DisplayCode := FDisplayCode;
    StatusSeq := FStatusSeq;
    ConnectedPlayers := 0;
    for I := 0 to High(FPlayers) do
      if FPlayers[I].Connected then
        Inc(ConnectedPlayers);
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.ClearPlayers;
begin
  EnterCriticalSection(FStatusLock);
  try
    SetLength(FPlayers, 0);
    FProfilesDirty := true;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.UpsertPlayer(const PlayerId, Name, Role: UTF8String; Slot, Difficulty: integer;
  const AvatarId, AvatarFile: UTF8String);
var
  I: integer;
begin
  if (PlayerId = '') then
    Exit;

  EnterCriticalSection(FStatusLock);
  try
    FProfilesDirty := true;
    for I := 0 to High(FPlayers) do
    begin
      if (FPlayers[I].PlayerId = PlayerId) then
      begin
        if (Name <> '') then
          FPlayers[I].Name := Name;
        if (Role <> '') then
          FPlayers[I].Role := Role;
        if (FPlayers[I].Slot > 0) and (FPlayers[I].Slot <> Slot) and
           (RemoteInputProcessor.AssignedPlayerId(SlotToPlayerIndex(FPlayers[I].Slot)) = PlayerId) then
          RemoteInputProcessor.ClearPlayerSlot(SlotToPlayerIndex(FPlayers[I].Slot));
        if (Slot >= 0) then
          FPlayers[I].Slot := Slot;
        FPlayers[I].Connected := true;
        FPlayers[I].Difficulty := Difficulty;
        FPlayers[I].AvatarId := AvatarId;
        FPlayers[I].AvatarFile := AvatarFile;
        Exit;
      end;
    end;

    SetLength(FPlayers, Length(FPlayers) + 1);
    FPlayers[High(FPlayers)].PlayerId := PlayerId;
    FPlayers[High(FPlayers)].Name := Name;
    FPlayers[High(FPlayers)].Role := Role;
    FPlayers[High(FPlayers)].Slot := Slot;
    FPlayers[High(FPlayers)].Connected := true;
    FPlayers[High(FPlayers)].Difficulty := Difficulty;
    FPlayers[High(FPlayers)].AvatarId := AvatarId;
    FPlayers[High(FPlayers)].AvatarFile := AvatarFile;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.SetPlayerConnected(const PlayerId: UTF8String; Connected: boolean);
var
  I: integer;
begin
  if (PlayerId = '') then
    Exit;

  EnterCriticalSection(FStatusLock);
  try
    for I := 0 to High(FPlayers) do
    begin
      if (FPlayers[I].PlayerId = PlayerId) then
      begin
        FPlayers[I].Connected := Connected;
        FProfilesDirty := true;
        if not Connected and (FPlayers[I].Slot > 0) and
           (RemoteInputProcessor.AssignedPlayerId(SlotToPlayerIndex(FPlayers[I].Slot)) = PlayerId) then
          RemoteInputProcessor.ClearPlayerSlot(SlotToPlayerIndex(FPlayers[I].Slot));
        Exit;
      end;
    end;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.RemovePlayer(const PlayerId: UTF8String);
var
  I: integer;
  J: integer;
begin
  if (PlayerId = '') then
    Exit;

  EnterCriticalSection(FStatusLock);
  try
    for I := 0 to High(FPlayers) do
    begin
      if (FPlayers[I].PlayerId = PlayerId) then
      begin
        if (FPlayers[I].Slot > 0) and
           (RemoteInputProcessor.AssignedPlayerId(SlotToPlayerIndex(FPlayers[I].Slot)) = PlayerId) then
          RemoteInputProcessor.ClearPlayerSlot(SlotToPlayerIndex(FPlayers[I].Slot));
        for J := I to High(FPlayers) - 1 do
          FPlayers[J] := FPlayers[J + 1];
        SetLength(FPlayers, Length(FPlayers) - 1);
        Exit;
      end;
    end;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.BuildPlayersJson(out ControllerPlayerId: UTF8String): string;
var
  I: integer;
  PlayerJson: string;
  SingingText: string;
  ConnectedText: string;
begin
  Result := '[';
  ControllerPlayerId := '';

  EnterCriticalSection(FStatusLock);
  try
    for I := 0 to High(FPlayers) do
    begin
      if (I > 0) then
        Result := Result + ',';

      if (FPlayers[I].Role = 'controller') and (ControllerPlayerId = '') then
        ControllerPlayerId := FPlayers[I].PlayerId;

      if (FPlayers[I].Role = 'singer') or (FPlayers[I].Role = 'controller') then
        SingingText := 'true'
      else
        SingingText := 'false';
      if FPlayers[I].Connected then
        ConnectedText := 'true'
      else
        ConnectedText := 'false';

      PlayerJson :=
        '{"slot":' + IntToStr(FPlayers[I].Slot) +
        ',"playerId":"' + JsonEscape(FPlayers[I].PlayerId) + '"' +
        ',"name":"' + JsonEscape(FPlayers[I].Name) + '"' +
        ',"connected":' + ConnectedText +
        ',"singing":' + SingingText +
        ',"role":"' + JsonEscape(FPlayers[I].Role) + '"' +
        '}';
      Result := Result + PlayerJson;
    end;
  finally
    LeaveCriticalSection(FStatusLock);
  end;

  Result := Result + ']';
end;

procedure TRemoteBridgeIPC.Start;
begin
  if (FThread <> nil) then
    Exit;

  // The main loop also samples local inputs while no bridge is running.
  // Always send the first snapshot to a new session.
  FLastInputState := '';
  FLastInputTick := 0;
  UpdateCompanionViews;
  FThread := TRemoteBridgeIPCThread.Create(Self);
  FThread.Start;
end;

procedure TRemoteBridgeIPC.UpdateCompanionViews;
begin
  InterlockedExchange(FCompanionViews, Ini.RemoteBridgeViewPolicy);
end;

procedure TRemoteBridgeIPC.Stop;
begin
  FinishPitchQueues(true);
  if (FThread = nil) then
    Exit;

  FThread.Terminate;
  FThread.WaitFor;
  FreeAndNil(FThread);
  ClearRoomStatus;
end;

procedure TRemoteBridgeIPC.SendAck(const PlayerId: UTF8String; CommandId: integer;
  Accepted: boolean; const Reason: UTF8String; GameStateSeq: integer);
begin
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendAck(PlayerId, CommandId, Accepted, Reason, GameStateSeq);
end;

procedure TRemoteBridgeIPC.SendSongStarted(SongSeq: integer; SongId: integer; MediaStartUs: int64;
  DurationUs: int64; const Title, Artist: UTF8String);
begin
  FinishPitchQueues(true);
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendSongStarted(SongSeq, SongId, MediaStartUs, DurationUs, Title, Artist);
end;

procedure TRemoteBridgeIPC.SendSongPaused(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
begin
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendSongPaused(SongSeq, MediaStartUs, DurationUs);
end;

procedure TRemoteBridgeIPC.SendSongResumed(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
begin
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendSongResumed(SongSeq, MediaStartUs, DurationUs);
end;

procedure TRemoteBridgeIPC.SendSongEnded(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
begin
  FinishPitchQueues(false);
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendSongEnded(SongSeq, MediaStartUs, DurationUs);
end;

procedure TRemoteBridgeIPC.SendPlayerAssigned(const PlayerId, Role: UTF8String; Slot: integer);
begin
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendPlayerAssigned(PlayerId, Role, Slot);
end;

procedure TRemoteBridgeIPC.SendJsonMessage(const JsonMessage: string);
begin
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) and (JsonMessage <> '') then
    TRemoteBridgeIPCThread(FThread).SendLine(JsonMessage + #10);
end;

function TRemoteBridgeIPC.PartyMicOwners(out Owners: TPartyMicOwners): boolean;
var I: integer;
begin
  Owners := nil;
  EnterCriticalSection(FStatusLock);
  try
    Result := FConnected;
    if not Result then Exit;
    SetLength(Owners, Length(FPlayers));
    for I := 0 to High(FPlayers) do
    begin
      Owners[I].PlayerId := FPlayers[I].PlayerId;
      Owners[I].Slot := FPlayers[I].Slot;
      Owners[I].Connected := FPlayers[I].Connected;
    end;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function InputColorHex(Index: integer): string;
var
  Color: TRGB;
begin
  Color := GetPlayerColor(Ini.PlayerColor[Index]);
  Result := '#' + IntToHex(Round(Color.R * 255), 2) +
    IntToHex(Round(Color.G * 255), 2) + IntToHex(Round(Color.B * 255), 2);
end;

procedure TRemoteBridgeIPC.PublishPartyMicInputs(SingerCount: integer; const LocalCounts: array of integer;
  const PhoneOwners: TPartyMicOwners);
var
  Message: TJSONObject;
  Entries: TJSONArray;
  Slot, StatusSeq: integer;
  Owner: TPartyMicOwner;
  PhoneSlot: boolean;
  State: string;
begin
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected then Exit;
    StatusSeq := FStatusSeq;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
  Message := TJSONObject.Create(['type', 'input.state', 'playerCount', SingerCount]);
  try
    Entries := TJSONArray.Create;
    Message.Add('inputs', Entries);
    for Slot := 1 to Length(LocalCounts) do
    begin
      PhoneSlot := false;
      for Owner in PhoneOwners do
        if Owner.Slot = Slot then PhoneSlot := true;
      if PhoneSlot then
        Entries.Add(TJSONObject.Create(['slot', Slot, 'local', false, 'source', 'server', 'name', '']))
      else if LocalCounts[Slot - 1] <> 0 then
        Entries.Add(TJSONObject.Create(['slot', Slot, 'local', true, 'source', 'local', 'name', '']));
    end;
    Entries := TJSONArray.Create;
    Message.Add('playerColors', Entries);
    for Slot := 0 to IMaxPlayerCount - 1 do Entries.Add(InputColorHex(Slot));
    State := Message.AsJSON;
  finally
    Message.Free;
  end;
  if (State = FLastInputState) and (StatusSeq = FPartyInputStatusSeq) then Exit;
  FLastInputState := State;
  FPartyInputStatusSeq := StatusSeq;
  SendJsonMessage(State);
end;

function TRemoteBridgeIPC.RequestPartyMicAssignment(const Assignments: TPartyMicAssignments): UTF8String;
var Message: TJSONObject; Entries: TJSONArray; Entry: TPartyMicAssignment;
begin
  Result := '';
  EnterCriticalSection(FStatusLock);
  try
    if not FConnected then Exit;
    Inc(FPartyMicRequestNumber);
    Result := 'party-mic-' + UIntToStr(FPartyMicRequestNumber);
    FPartyMicRequestId := Result;
    FPartyMicRequestStatus := pmrsPending;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
  Message := TJSONObject.Create(['type', 'party.mic.assign', 'requestId', string(Result)]);
  try
    Entries := TJSONArray.Create;
    Message.Add('assignments', Entries);
    for Entry in Assignments do
      Entries.Add(TJSONObject.Create(['playerId', string(Entry.PlayerId),
        'fromSlot', Entry.FromSlot, 'slot', Entry.Slot]));
    SendJsonMessage(Message.AsJSON);
  finally
    Message.Free;
  end;
end;

function TRemoteBridgeIPC.PartyMicRequestStatus(const RequestId: UTF8String): TPartyMicRequestStatus;
begin
  Result := pmrsUnknown;
  EnterCriticalSection(FStatusLock);
  try
    if FConnected and (RequestId <> '') and (RequestId = FPartyMicRequestId) then
      Result := FPartyMicRequestStatus;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

procedure TRemoteBridgeIPC.AcceptPartyMicAck(const RequestId: UTF8String; Accepted: boolean);
begin
  EnterCriticalSection(FStatusLock);
  try
    if (RequestId <> '') and (RequestId = FPartyMicRequestId) and
       (FPartyMicRequestStatus = pmrsPending) then
      if Accepted then FPartyMicRequestStatus := pmrsAccepted
      else FPartyMicRequestStatus := pmrsRejected;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
end;

function TRemoteBridgeIPC.SendGameState(const State: UTF8String; SongSeq: integer;
  PlaylistSize: integer): integer;
var
  PlayersJson: string;
  ControllerPlayerId: UTF8String;
begin
  Inc(FGameStateSeq);
  Result := FGameStateSeq;
  PlayersJson := BuildPlayersJson(ControllerPlayerId);
  if (FThread <> nil) and (FThread is TRemoteBridgeIPCThread) then
    TRemoteBridgeIPCThread(FThread).SendGameState(
      Result,
      State,
      SongSeq,
      PlaylistSize,
      PlayersJson,
      ControllerPlayerId,
      (Copy(State, 1, 6) = 'party_') or
        ((State <> 'main_menu') and
          ((Assigned(Party) and Party.bPartyGame) or
           (Assigned(ScreenSong) and (ScreenSong.Mode = smPartyTournament))))
    );
end;

{ TRemoteBridgeIPCThread }

constructor TRemoteBridgeIPCThread.Create(Owner: TRemoteBridgeIPC);
begin
  inherited Create(true);
  FreeOnTerminate := false;
  FOwner := Owner;
  FServerUrl := Ini.RemoteBridgeServerUrl;
  InitCriticalSection(FQueueLock);
  FSendQueue := TStringList.Create;
end;

destructor TRemoteBridgeIPCThread.Destroy;
begin
  FSendQueue.Free;
  DoneCriticalSection(FQueueLock);
  inherited;
end;

function TRemoteBridgeIPCThread.SendLine(const Line: string; Diagnostic: boolean): boolean;
begin
  Result := false;
  // Only list operations hold this lock. The transport runs outside it.
  EnterCriticalSection(FQueueLock);
  try
    if Terminated then Exit;
    // Drop optional comparisons before they can crowd out game state or audio.
    if Diagnostic and (FSendQueue.Count >= 16) then Exit;
    if (FSendQueue.Count >= 128) or (FSendQueueBytes + Length(Line) > 32 * 1024 * 1024) then
    begin
      Log.LogWarn('Native bridge output queue full; update dropped', 'Remote Bridge IPC');
      Exit;
    end;
    FSendQueue.Add(Line);
    Inc(FSendQueueBytes, Length(Line));
    Result := true;
  finally
    LeaveCriticalSection(FQueueLock);
  end;
end;

procedure TRemoteBridgeIPCThread.SendAck(const PlayerId: UTF8String; CommandId: integer;
  Accepted: boolean; const Reason: UTF8String; GameStateSeq: integer);
var
  AcceptedText: string;
  ReasonText: string;
begin
  if Accepted then
    AcceptedText := 'true'
  else
    AcceptedText := 'false';

  if (Reason = '') then
    ReasonText := 'null'
  else
    ReasonText := '"' + JsonEscape(Reason) + '"';

  SendLine(
    '{"type":"ack","protocol":1,"playerId":"' + JsonEscape(PlayerId) +
    '","commandId":' + IntToStr(CommandId) +
    ',"accepted":' + AcceptedText +
    ',"reason":' + ReasonText +
    ',"gameStateSeq":' + IntToStr(GameStateSeq) +
    '}' + #10
  );
end;

function RemoteAudioSourceField: string;
begin
  // Match the dominant live stream, including fallback after a decoder failure.
  if AudioPlayback.HasInstrumentalTrack and (AudioPlayback.GetVocalsBalance < 0.5) then
    Result := ',"audioSource":"instrumental"'
  else
    Result := ',"audioSource":"audio"';
  if AudioPlayback.HasInstrumentalTrack then
    Result := Result + ',"vocalsPercent":' + IntToStr(Round(100 * AudioPlayback.GetVocalsBalance));
end;

procedure TRemoteBridgeIPCThread.SendSongStarted(SongSeq: integer; SongId: integer; MediaStartUs: int64;
  DurationUs: int64; const Title, Artist: UTF8String);
var
  Paths: string;
begin
  // Called on the game thread. The native relay strips both private paths
  // before forwarding or caching the public song clock.
  Paths := '';
  if Assigned(CurrentSong) and Assigned(CurrentSong.Audio) then
  begin
    Paths := ',"audioPath":"' + JsonEscape(CurrentSong.Path.Append(CurrentSong.Audio).ToUTF8) + '"';
    if AudioPlayback.HasInstrumentalTrack and Assigned(CurrentSong.Karaoke) then
      Paths := Paths + ',"instrumentalPath":"' + JsonEscape(CurrentSong.Path.Append(CurrentSong.Karaoke).ToUTF8) + '"';
  end;
  SendLine(
    '{"type":"song.started","protocol":1' +
    Paths + RemoteAudioSourceField +
    ',"songSeq":' + IntToStr(SongSeq) +
    ',"songId":' + IntToStr(SongId) +
    ',"mediaStartUs":' + IntToStr(MediaStartUs) +
    ',"durationUs":' + IntToStr(DurationUs) +
    ',"title":"' + JsonEscape(Title) + '"' +
    ',"artist":"' + JsonEscape(Artist) + '"' +
    RemoteScoringClockFields +
    '}' + #10
  );
end;

procedure TRemoteBridgeIPCThread.SendPlayerAssigned(const PlayerId, Role: UTF8String; Slot: integer);
begin
  if (PlayerId = '') or (Slot < 0) then
    Exit;

  SendLine(
    '{"type":"player.assigned","protocol":1' +
    ',"playerId":"' + JsonEscape(PlayerId) + '"' +
    ',"slot":' + IntToStr(Slot) +
    ',"role":"' + JsonEscape(Role) + '"' +
    '}' + #10
  );
end;

procedure TRemoteBridgeIPCThread.SendGameState(Seq: integer; const State: UTF8String;
  SongSeq: integer; PlaylistSize: integer; const PlayersJson: string;
  const ControllerPlayerId: UTF8String; PartyActive: boolean);
var
  ControllerJson: string;
begin
  if (ControllerPlayerId = '') then
    ControllerJson := 'null'
  else
    ControllerJson := '"' + JsonEscape(ControllerPlayerId) + '"';

  SendLine(
    '{"type":"game.state","protocol":1' +
    ',"seq":' + IntToStr(Seq) +
    ',"state":"' + JsonEscape(State) + '"' +
    ',"songSeq":' + IntToStr(SongSeq) +
    ',"partyActive":' + LowerCase(BoolToStr(PartyActive, true)) +
    ',"players":' + PlayersJson +
    ',"controllerPlayerId":' + ControllerJson +
    ',"playlistSize":' + IntToStr(PlaylistSize) +
    '}' + #10
  );
end;

procedure TRemoteBridgeIPCThread.SendSongEvent(const EventType: string; SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
begin
  SendLine(
    '{"type":"' + JsonEscape(UTF8String(EventType)) + '","protocol":1' +
    RemoteScoringClockFields +
    ',"songSeq":' + IntToStr(SongSeq) +
    ',"mediaStartUs":' + IntToStr(MediaStartUs) +
    ',"durationUs":' + IntToStr(DurationUs) +
    '}' + #10
  );
end;

procedure TRemoteBridgeIPCThread.SendSongPaused(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
begin
  SendSongEvent('song.paused', SongSeq, MediaStartUs, DurationUs);
end;

procedure TRemoteBridgeIPCThread.SendSongResumed(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
begin
  SendSongEvent('song.resumed', SongSeq, MediaStartUs, DurationUs);
end;

procedure TRemoteBridgeIPCThread.SendSongEnded(SongSeq: integer; MediaStartUs: int64; DurationUs: int64);
var I: integer; PlayersJson: string;
begin
  PlayersJson := '[';
  for I := 0 to High(Player) do
  begin
    if I > 0 then PlayersJson := PlayersJson + ',';
    PlayersJson := PlayersJson + '{"slot":' + IntToStr(I + 1) +
        ',"score":' + IntToStr(Player[I].ScoreInt) +
        ',"scoreLine":' + IntToStr(Player[I].ScoreLineInt) +
        ',"scoreGolden":' + IntToStr(Player[I].ScoreGoldenInt) +
        ',"scoreTotal":' + IntToStr(Player[I].ScoreTotalInt) + '}';
  end;
  SendLine('{"type":"song.ended","protocol":1,"songSeq":' + IntToStr(SongSeq) +
      ',"mediaStartUs":' + IntToStr(MediaStartUs) + ',"durationUs":' + IntToStr(DurationUs) +
      ',"players":' + PlayersJson + ']}' + #10);
end;

procedure TRemoteBridgeIPCThread.Execute;
begin
  ExecuteNative;
end;

function TRemoteBridgeIPCThread.SendNativeMessage(Message: TJSONObject): boolean;
begin
  Result := FNativeRelay.Send(Message);
end;

procedure TRemoteBridgeIPCThread.FlushNativeWrites;
var I: integer;
    Line: string;
    Data: TJSONData;
    Accepted: boolean;
begin
  for I := 1 to 8 do
  begin
    EnterCriticalSection(FQueueLock);
    try
      if FSendQueue.Count = 0 then Exit;
      Line := FSendQueue[0];
    finally LeaveCriticalSection(FQueueLock); end;
    Accepted := true;
    Data := nil;
    try
      try
        Data := GetJSON(Trim(Line));
        if Data.JSONType = jtObject then
          Accepted := FNativeProtocol.FromGame(TJSONObject(Data));
      except
        Log.LogWarn('Invalid native relay output message', 'Remote relay');
      end;
    finally Data.Free; end;
    if not Accepted then Exit;
    EnterCriticalSection(FQueueLock);
    try
      FSendQueue.Delete(0);
      Dec(FSendQueueBytes, Length(Line));
    finally LeaveCriticalSection(FQueueLock); end;
  end;
end;

procedure TRemoteBridgeIPCThread.ExecuteNative;
var Url: string;
    Shutdown: TJSONObject;
    LoopStart, TickEnd, WriteEnd, MediaEnd, PreviousEnd, GapMs: QWord;
    Chunk: integer;
begin
  FNativeRelay := TRemoteRelaySession.Create;
  FNativeProtocol := TRemoteRelayProtocol.Create;
  try
    FNativeRelay.OnMessage := FNativeProtocol.FromRelay;
    FNativeProtocol.OnGame := HandleMessage;
    FNativeProtocol.OnSend := SendNativeMessage;
    Url := GetEnvironmentVariable('USDX_REMOTE_SERVER');
    if Url = '' then Url := FServerUrl;
    if Url = '' then Url := DEFAULT_REMOTE_BRIDGE_SERVER_URL;
    if (GetEnvironmentVariable('USCE_APPIMAGE_NO_CA') = '1') and
       SameText(Copy(Url, 1, 6), 'wss://') then
      Log.LogWarn('AppImage found no system CA bundle or hashed certificate directory. ' +
        'Install ca-certificates or set SSL_CERT_FILE to a trusted CA bundle.', 'Remote relay');
    FNativeRelay.Start(Url, GetEnvironmentVariable('USCE_RAW_AUDIO_LIBRARY'), USCE_VERSION,
      PhoneAudio.SupportsCaptureTimestamps, PhoneAudio.SupportsPhoneThreshold,
      PhoneAudio.SupportsPitchCursor and (GetEnvironmentVariable('USCE_AUDIO_DETECTOR') <> 'amdf') and
        (StrToIntDef(GetEnvironmentVariable('USCE_AUDIO_WINDOW'), CaptureWindowSamples) <> 1024),
      PhoneAudio.Enabled);
    Log.LogStatus('In-process relay enabled', 'Remote relay');
    PreviousEnd := GetTickCount64;
    while not Terminated do
    begin
      LoopStart := GetTickCount64;
      GapMs := LoopStart - PreviousEnd;
      FNativeRelay.SetCompanionViews(InterlockedExchangeAdd(FOwner.FCompanionViews, 0));
      FNativeRelay.Tick;
      TickEnd := GetTickCount64;
      FlushNativeWrites;
      WriteEnd := GetTickCount64;
      // Drain a small round-robin batch after control traffic. Always yield
      // between batches, even when many phones have outstanding credit.
      for Chunk := 1 to 4 do
      begin
        FNativeProtocol.TickMedia;
        if GetTickCount64 - WriteEnd >= 2 then Break;
      end;
      MediaEnd := GetTickCount64;
      if (MediaEnd - LoopStart >= 250) or (GapMs >= 250) then
        Log.LogWarn(Format('gapMs=%d relayMs=%d writeMs=%d mediaMs=%d registered=%s',
          [GapMs, TickEnd-LoopStart, WriteEnd-TickEnd, MediaEnd-WriteEnd,
           BoolToStr(FNativeRelay.Registered, true)]), 'Remote relay timing');
      PreviousEnd := MediaEnd;
      Sleep(5);
    end;
    Shutdown := TJSONObject.Create(['type', 'host.shutdown', 'reason', 'game_exit']);
    try
      if FNativeRelay.Registered then
      begin
        FNativeRelay.Send(Shutdown);
        Sleep(50);
      end;
    finally Shutdown.Free; end;
  finally
    FreeAndNil(FNativeRelay);
    FreeAndNil(FNativeProtocol);
  end;
end;

procedure TRemoteBridgeIPCThread.HandleMessage(Obj: TJSONObject);
var
  MessageType: string;
  DisplayCode: string;
  CalibrationReply: TJSONObject;
begin
  MessageType := JsonGetString(Obj, 'type', '');
  if PhoneAudio.Enabled and ((Pos('p2p.', MessageType) = 1) or
    (Pos('room.', MessageType) = 1) or (Pos('player.', MessageType) = 1) or
    (MessageType = 'audio.pcm') or (MessageType = 'audio.calibration.pcm') or
    (MessageType = 'remote.players.snapshot') or (MessageType = 'bridge.ready') or
    (MessageType = 'bridge.disconnected')) then
    PhoneAudio.Signal(UTF8String(Obj.AsJSON));
  if (MessageType = 'bridge.ready') then
  begin
    DisplayCode := JsonGetString(Obj, 'displayCode', '');
    if (DisplayCode <> '') then
      FOwner.SetRoomStatus(true, UTF8String(DisplayCode));
  end
  else if (MessageType = 'room.created') then
  begin
    DisplayCode := JsonGetString(Obj, 'displayCode', '');
    if (DisplayCode <> '') then
    begin
      FOwner.SetRoomStatus(true, UTF8String(DisplayCode), JsonGetInt(Obj, 'maxPhoneMicSlots', LegacyPhoneMicSlots));
      FOwner.SetPartyAudienceSupported(JsonGetBool(Obj, 'partyAudienceV1', false), JsonGetBool(Obj, 'partyCheerV1', false));
      FOwner.SetPartyQuizSupported(JsonGetBool(Obj, 'partyQuizV1', false),
        JsonGetBool(Obj, 'partyQuizBuzzerV1', false));
      FOwner.SetPartyFormationSupported(JsonGetBool(Obj, 'partyFormationV1', false),
        JsonGetBool(Obj, 'partyRosterEditV1', false));
      if NativeRelayRequested then Log.LogStatus('Room code: ' + DisplayCode, 'Remote relay');
    end;
  end
  else if (MessageType = 'room.resumed') then
  begin
    DisplayCode := JsonGetString(Obj, 'displayCode', '');
    if (DisplayCode <> '') then
    begin
      FOwner.SetRoomStatus(true, UTF8String(DisplayCode), JsonGetInt(Obj, 'maxPhoneMicSlots', LegacyPhoneMicSlots));
      FOwner.SetPartyAudienceSupported(JsonGetBool(Obj, 'partyAudienceV1', false), JsonGetBool(Obj, 'partyCheerV1', false));
      FOwner.SetPartyQuizSupported(JsonGetBool(Obj, 'partyQuizV1', false),
        JsonGetBool(Obj, 'partyQuizBuzzerV1', false));
      if Assigned(FOwner.OnPartyQuiz) and (Obj.Get('interruptedQuizId', '') <> '') then
        FOwner.OnPartyQuiz(Obj);
      FOwner.SetPartyFormationSupported(JsonGetBool(Obj, 'partyFormationV1', false),
        JsonGetBool(Obj, 'partyRosterEditV1', false));
    end;
  end
  else if (MessageType = 'remote.players.snapshot') then
    HandlePlayersSnapshot(Obj)
  else if (MessageType = 'player.joined') or (MessageType = 'player.assigned') then
    HandlePlayerAssigned(Obj)
  else if (MessageType = 'settings.update') then
    HandleSettingsUpdate(Obj)
  else if (MessageType = 'audio.pitch.prepared') then
    FOwner.AcceptPreparedPitch(Obj)
  else if (MessageType = 'audio.pitch.debug') then
    FOwner.SetPitchDebug(JsonGetInt(Obj, 'slot', 0) - 1,
      UTF8String(JsonGetString(Obj, 'playerId', '')), JsonGetBool(Obj, 'enabled', false),
      JsonGetBool(Obj, 'compare', true), JsonGetBool(Obj, 'recovery', false))
  else if (MessageType = 'audio.calibration.request') then
  begin
    if not PhoneAudio.Enabled or not PhoneAudio.Calibration.Queue(
      JsonGetInt(Obj, 'slot', 0) - 1, UTF8String(JsonGetString(Obj, 'playerId', '')),
      UTF8String(JsonGetString(Obj, 'requestId', '')),
      JsonGetInt(Obj, 'clockUncertaintyMs', -1), int64(GetTickCount64) * 1000) then
    begin
      CalibrationReply := TJSONObject.Create(['type', 'audio.calibration.result',
        'playerId', JsonGetString(Obj, 'playerId', ''),
        'requestId', JsonGetString(Obj, 'requestId', ''),
        'accepted', false, 'reason', 'request_not_ready', 'scope', 'digital-path']);
      try FOwner.SendJsonMessage(CalibrationReply.AsJSON);
      finally CalibrationReply.Free; end;
    end;
  end
  else if (MessageType = 'audio.calibration.cancel') then
    PhoneAudio.Calibration.Cancel(JsonGetInt(Obj, 'slot', 0) - 1,
      UTF8String(JsonGetString(Obj, 'playerId', '')),
      UTF8String(JsonGetString(Obj, 'requestId', '')))
  else if (MessageType = 'player.disconnected') then
    HandlePlayerDisconnected(Obj)
  else if (MessageType = 'player.left') then
    HandlePlayerLeft(Obj)
  else if (MessageType = 'party.formation.state') or (MessageType = 'party.formation.ready') or
    (MessageType = 'party.formation.ack') or (MessageType = 'party.formation.request') then
  begin
    if Assigned(FOwner.OnPartyFormation) then FOwner.OnPartyFormation(Obj);
  end
  else if MessageType = 'party.seat.claim' then
  begin
    if Assigned(FOwner.OnPartySeat) then FOwner.OnPartySeat(Obj);
  end
  else if MessageType = 'party.audience.result' then
  begin
    if Assigned(FOwner.OnPartyAudience) then FOwner.OnPartyAudience(Obj);
  end
  else if (MessageType = 'party.quiz.buzz') or (MessageType = 'party.quiz.guess') or (MessageType = 'party.quiz.ack') then
  begin
    if Assigned(FOwner.OnPartyQuiz) then FOwner.OnPartyQuiz(Obj);
  end
  else if MessageType = 'party.mic.ack' then
    FOwner.AcceptPartyMicAck(UTF8String(JsonGetString(Obj, 'requestId', '')),
      JsonGetBool(Obj, 'accepted', false))
  else if (MessageType = 'control.command') then
    HandleControlCommand(Obj)
  else if (MessageType = 'bridge.disconnected') then
  begin
    FOwner.ClearRoomStatus;
  end;
end;

procedure TRemoteBridgeIPC.RefreshRemoteInputs(RefreshProfiles: boolean = false);
var
  Count, RosterCount, I, Slot, A, Other, Color: integer;
  NewProfile, HaveSnapshot, ColorsChanged, EditingSetup, UpdateLevel, UpdateAvatar: boolean;
  Previous: TRemoteBridgePlayer;
  Local: TBooleanDynArray;
  InputState, SourceName: string;
  Remote, LocalInput: boolean;
  Profiles, PreviousProfiles: TRemoteBridgePlayers;
begin
  // Challenge controls its own two-player roster throughout a heat.
  if Assigned(ScreenSong) and (ScreenSong.Mode = smPartyTournament) then Exit;
  if Assigned(Party) and Party.bPartyGame then
  begin
    if Assigned(Display) and (Display.CurrentScreen = @ScreenPartyNewRound) then
      Party.RefreshMicHandoff;
    Exit;
  end;
  EnterCriticalSection(FStatusLock);
  try
    HaveSnapshot := FProfilesDirty or RefreshProfiles;
    if HaveSnapshot then
      Profiles := Copy(FPlayers);
    FProfilesDirty := false;
  finally
    LeaveCriticalSection(FStatusLock);
  end;
  if Assigned(ScreenName) then Count := ScreenName.ActivePlayerCount
  else Count := UIni.IPlayersVals[Ini.Players];
  RosterCount := Count;
  EditingSetup := Assigned(ScreenName) and (Display.CurrentScreen = @ScreenName);
  if EditingSetup then
    RosterCount := ScreenName.SelectedPlayerCount;
  ColorsChanged := false;
  if HaveSnapshot then
  begin
    PreviousProfiles := FAppliedProfiles;
    SetLength(PreviousProfiles, IMaxPlayerCount);
    FAppliedProfiles := nil;
    SetLength(FAppliedProfiles, IMaxPlayerCount);
    // Player[] can still describe the previous song, or be empty at startup.
    for I := 0 to High(Profiles) do
      if Profiles[I].Connected and ((Profiles[I].Role = 'singer') or
        (Profiles[I].Role = 'controller')) and (Profiles[I].Slot <= IMaxPlayerCount) and
        (Profiles[I].Slot > RosterCount) then RosterCount := Profiles[I].Slot;
  end;
  for I := 0 to High(Profiles) do
  begin
    Slot := Profiles[I].Slot - 1;
    if (Slot < 0) or (Slot >= IMaxPlayerCount) or
      ((Profiles[I].Role <> 'singer') and (Profiles[I].Role <> 'controller')) or
      not Profiles[I].Connected then Continue;
    Previous := PreviousProfiles[Slot];
    NewProfile := not Previous.Connected or (Previous.PlayerId <> Profiles[I].PlayerId) or
      (Previous.Name <> Profiles[I].Name) or (Ini.Name[Slot] <> Profiles[I].Name);
    FAppliedProfiles[Slot] := Profiles[I];
    Ini.Name[Slot] := Profiles[I].Name;
    // Forced refreshes at song start must not overwrite remembered or locally
    // edited settings. Apply explicit phone changes independently per field.
    UpdateLevel := (Ini.FixedDifficulty = 0) and (NewProfile or
      (Previous.Difficulty <> Profiles[I].Difficulty));
    UpdateAvatar := NewProfile or (Previous.AvatarId <> Profiles[I].AvatarId) or
      (Previous.AvatarFile <> Profiles[I].AvatarFile);
    if UpdateLevel then Ini.PlayerLevel[Slot] := Profiles[I].Difficulty;
    if UpdateAvatar then
    begin
      Ini.PlayerAvatar[Slot] := '';
      for A := 0 to High(AvatarsMD5) do
        if (Profiles[I].AvatarId <> '') and (AvatarsMD5[A] = Profiles[I].AvatarId) or
          ((Profiles[I].AvatarFile <> '') and (A <= High(AvatarsList)) and
           Assigned(AvatarsList[A]) and
           (AvatarsList[A].GetName.ToUTF8 = Profiles[I].AvatarFile)) then
        begin
          Ini.PlayerAvatar[Slot] := AvatarsMD5[A];
          Break;
        end;
    end;
    Color := Ini.PlayerColor[Slot];
    if NewProfile and Ini.RecallProfile(Ini.Name[Slot], Ini.PlayerAvatar[Slot], Color,
      Ini.PlayerLevel[Slot]) then
    begin
      for Other := 0 to RosterCount - 1 do
        if (Other <> Slot) and (Ini.PlayerColor[Other] = Color) then
          Color := Ini.PlayerColor[Slot];
      if Ini.PlayerColor[Slot] <> Color then
      begin
        Ini.PlayerColor[Slot] := Color;
        Ini.SingColor[Slot] := Color;
        ColorsChanged := true;
      end;
    end;
    // Setup holds unconfirmed edits. A phone snapshot must not reload other
    // players or unchanged fields from the last confirmed settings.
    if EditingSetup then
      ScreenName.SyncSetupProfile(Slot, NewProfile, UpdateLevel, UpdateAvatar);
    if Slot <= High(Player) then
    begin
      Player[Slot].Name := Ini.Name[Slot];
      if Display.CurrentScreen <> @ScreenSing then Player[Slot].Level := Ini.EffectiveLevel(Ini.PlayerLevel[Slot]);
    end;
    if Assigned(ScreenSing) then ScreenSing.PlayerNames[Slot + 1] := Ini.Name[Slot];
  end;
  if ColorsChanged then
  begin
    LoadPlayersColors;
    if Assigned(ScreenSing) then LoadSingScreenTextures(true);
    // Rebuild on the next score transition, never free an active screen.
    if Assigned(ScreenScore) then ScreenScore.PlayerColorsChanged := true;
  end;
  if Assigned(ScreenSing) and (Display.CurrentScreen = @ScreenSing) and
    (Display.NextScreen = nil) then ScreenSing.RefreshInputRoster(Count);
  if (FLastInputTick = 0) or (GetTickCount64 - FLastInputTick >= 100) then
  begin
    FLastInputTick := GetTickCount64;
    if Assigned(ScreenName) then
      AudioInputProcessor.CheckPlayersConfig(ScreenName.LocalPlayerCount, Local)
    else
      AudioInputProcessor.CheckPlayersConfig(IMaxPlayerCount, Local);
    InputState := '{"type":"input.state","playerCount":' + IntToStr(Count) + ',"inputs":[';
    Slot := 0;
    for I := 0 to IMaxPlayerCount - 1 do
    begin
      Remote := RemoteInputProcessor.HasAssignedPlayer(I);
      LocalInput := (I < Length(Local)) and Local[I];
      if not LocalInput and not Remote then Continue;
      if Slot > 0 then InputState := InputState + ',';
      Inc(Slot);
      case PlayerInputSource(I) of
        pisLocal: SourceName := 'local';
        pisDirect: SourceName := 'direct';
        else SourceName := 'server';
      end;
      InputState := InputState + '{"slot":' + IntToStr(I+1) + ',"local":' + LowerCase(BoolToStr(LocalInput,true)) +
        ',"source":"' + SourceName + '","name":"' + JsonEscape(Ini.Name[I]) + '"}';
    end;
    InputState := InputState + '],"playerColors":[';
    for I := 0 to IMaxPlayerCount - 1 do
    begin
      if I > 0 then InputState := InputState + ',';
      InputState := InputState + '"' + InputColorHex(I) + '"';
    end;
    InputState := InputState + ']}';
    if InputState <> FLastInputState then
    begin
      SendJsonMessage(InputState);
      FLastInputState := InputState;
    end;
  end;
  if Assigned(ScreenName) and
    ((Display.CurrentScreen = @ScreenName) or (Display.CurrentScreen = @ScreenSong)) and
    ((Length(Profiles) > 0) or
     ((Display.CurrentScreen = @ScreenSong) and (PlayersPlay <> Count))) then
    ScreenName.LoadPlayersFromIni(true, EditingSetup);
end;

procedure TRemoteBridgeIPCThread.HandlePlayersSnapshot(Obj: TJSONObject);
var Data: TJSONData; Players: TJSONArray; Entry: TJSONObject; I: integer;
begin
  Data := Obj.Find('players');
  if (Data = nil) or (Data.JSONType <> jtArray) then Exit;
  Players := TJSONArray(Data);
  FOwner.ClearPlayers;
  for I := 0 to IMaxPlayerCount - 1 do
    RemoteInputProcessor.ClearPlayerSlot(I);
  for I := 0 to Players.Count - 1 do
    if Players.Items[I].JSONType = jtObject then
    begin
      Entry := TJSONObject(Players.Items[I]);
      HandlePlayerAssigned(Entry, true);
      FOwner.SetPlayerConnected(UTF8String(JsonGetString(Entry, 'playerId', '')),
          JsonGetBool(Entry, 'connected', true));
    end;
end;

procedure TRemoteBridgeIPCThread.HandlePlayerAssigned(Obj: TJSONObject; FromSnapshot: boolean);
var
  Slot: integer;
  PlayerIndex: integer;
  PlayerId: UTF8String;
  Name: UTF8String;
  Role: UTF8String;
  MicDelayMs: integer;
  Difficulty: integer;
  DifficultyText: string;
  DifficultyData: TJSONData;
begin
  Slot := JsonGetInt(Obj, 'slot', 0);
  PlayerIndex := SlotToPlayerIndex(Slot);
  PlayerId := UTF8String(JsonGetString(Obj, 'playerId', ''));
  Name := UTF8String(JsonGetString(Obj, 'name', ''));
  Role := UTF8String(JsonGetString(Obj, 'role', 'singer'));
  MicDelayMs := JsonGetInt(Obj, 'micDelayMs', 0);
  DifficultyText := LowerCase(JsonGetString(Obj, 'difficulty',
    JsonGetString(Obj, 'difficultyMode', 'medium')));
  Difficulty := 1;
  if (DifficultyText = 'easy') or (DifficultyText = '0') then Difficulty := 0;
  if (DifficultyText = 'hard') or (DifficultyText = '2') then Difficulty := 2;
  DifficultyData := Obj.Find('difficulty');
  if (DifficultyData <> nil) and (DifficultyData.JSONType = jtNumber) then
  begin
    Difficulty := JsonGetInt(Obj, 'difficulty', 1);
    if (Difficulty < 0) or (Difficulty > 2) then Difficulty := 1;
  end;
  FOwner.UpsertPlayer(PlayerId, Name, Role, Slot, Difficulty,
    UTF8String(JsonGetString(Obj, 'avatarId', '')),
    UTF8String(JsonGetString(Obj, 'avatarFile', '')));
  if (Slot > 0) then
    RemoteInputProcessor.AssignPlayerSlot(
      PlayerIndex,
      PlayerId,
      Role,
      Slot,
      MicDelayMs,
      UTF8String(JsonGetString(Obj, 'microphoneCalibrationId', ''))
    );
  // A snapshot already reflects the relay assignments. Echoing the entire
  // roster would crowd out other updates and replay stale slot changes.
  if not FromSnapshot then FOwner.SendPlayerAssigned(PlayerId, Role, Slot);
end;

procedure TRemoteBridgeIPCThread.HandleSettingsUpdate(Obj: TJSONObject);
const
  NO_DELAY_VALUE = -MaxInt;
var
  Slot: integer;
  PlayerIndex: integer;
  MicDelayMs: integer;
  SettingsData: TJSONData;
  Settings: TJSONObject;
begin
  Slot := JsonGetInt(Obj, 'slot', 0);
  if (Slot <= 0) then
    Slot := JsonGetInt(Obj, 'playerSlot', 0);
  if (Slot <= 0) then
    Exit;

  MicDelayMs := JsonGetInt(Obj, 'micDelayMs',
    JsonGetInt(Obj, 'playerDelayMs', NO_DELAY_VALUE));

  SettingsData := Obj.Find('settings');
  if (SettingsData <> nil) and (SettingsData.JSONType = jtObject) then
  begin
    Settings := TJSONObject(SettingsData);
    MicDelayMs := JsonGetInt(Settings, 'micDelayMs',
      JsonGetInt(Settings, 'playerDelayMs', MicDelayMs));
  end;

  if (MicDelayMs = NO_DELAY_VALUE) then
    Exit;

  PlayerIndex := SlotToPlayerIndex(Slot);
  RemoteInputProcessor.SetPlayerDelayMs(PlayerIndex, MicDelayMs);
end;

procedure TRemoteBridgeIPCThread.HandlePlayerDisconnected(Obj: TJSONObject);
begin
  FOwner.SetPlayerConnected(UTF8String(JsonGetString(Obj, 'playerId', '')), false);
end;

procedure TRemoteBridgeIPCThread.HandlePlayerLeft(Obj: TJSONObject);
begin
  FOwner.RemovePlayer(UTF8String(JsonGetString(Obj, 'playerId', '')));
end;

procedure TRemoteBridgeIPCThread.HandleControlCommand(Obj: TJSONObject);
var
  Command: TRemoteControlCommand;
  Slot: integer;
  PlayerIndex: integer;
  ArgsData: TJSONData;
  Args: TJSONObject;
  SongIds: TJSONArray;
  ArgsText: UTF8String;
  ArgsIndex: integer;
  ArgsItemIndex: integer;
  I: integer;
begin
  if not TryParseRemoteControlCommand(
    UTF8String(JsonGetString(Obj, 'command', '')),
    Command
  ) then
    Exit;

  Slot := JsonGetInt(Obj, 'slot', 0);
  if (Slot <= 0) then
    Slot := JsonGetInt(Obj, 'playerSlot', 0);
  PlayerIndex := SlotToPlayerIndex(Slot);
  ArgsText := '';
  ArgsIndex := -1;
  ArgsItemIndex := -1;
  ArgsData := Obj.Find('args');
  if (ArgsData <> nil) and (ArgsData.JSONType = jtObject) then
  begin
    Args := TJSONObject(ArgsData);
    ArgsText := UTF8String(JsonGetString(Args, 'text', ''));
    SongIds := JsonFindArray(Args, 'songIds');
    if (SongIds <> nil) then
    begin
      ArgsText := '';
      for I := 0 to SongIds.Count - 1 do
      begin
        if (I > 0) then
          ArgsText := ArgsText + ',';
        ArgsText := ArgsText + UTF8String(IntToStr(SongIds.Items[I].AsInteger));
      end;
    end;
    if Command = rccContinuousStart then ArgsText := UTF8String(Args.AsJSON);
    ArgsIndex := JsonGetInt(Args, 'playlistIndex',
      JsonGetInt(Args, 'songId', JsonGetInt(Args, 'index', -1)));
    ArgsItemIndex := JsonGetInt(Args, 'itemIndex', JsonGetInt(Args, 'songId', -1));
    if Command = rccContinuousConfirm then ArgsIndex := JsonGetInt(Args, 'handoffId', -1);
  end;

  if Assigned(FOwner.OnCommand) then
    FOwner.OnCommand(
      PlayerIndex,
      UTF8String(JsonGetString(Obj, 'playerId', '')),
      Command,
      JsonGetInt(Obj, 'commandId', 0),
      ArgsText,
      ArgsIndex,
      ArgsItemIndex
    );
end;

end.
