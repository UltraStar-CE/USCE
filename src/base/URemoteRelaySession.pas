{ Pascal-owned relay session. Call Tick from a dedicated I/O thread, never a
  native callback. Room credentials stay in memory and are not logged. }
unit URemoteRelaySession;

{$IFDEF FPC}{$MODE Delphi}{$H+}{$ENDIF}

interface

uses SysUtils, fpjson, URemoteRelaySocket;

type
  TRelayMessageEvent = procedure(Message: TJSONObject) of object;
  TRemoteRelaySession = class
  private
    FSocket: TRemoteRelaySocket;
    FUrl, FLibraryPath, FGameVersion: string;
    FRoomId, FHostToken, FDisplayCode: UTF8String;
    FHelloSent, FRunning, FRegistered: boolean;
    FRetryAt, FHeartbeatAt, FOpenedAt: QWord;
    FOnMessage: TRelayMessageEvent;
    FViewsPolicy: LongInt;
    FViewsDirty: boolean;
    FCaptureTimestamps: boolean;
    FPhoneThreshold, FPitchDebug, FRawPcm: boolean;
    procedure Hello;
    procedure Handle(Message: TJSONObject);
    procedure Heartbeat;
    procedure SendCompanionViews;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start(const Url, LibraryPath, GameVersion: string; CaptureTimestamps: boolean = false;
      PhoneThreshold: boolean = false; PitchDebug: boolean = false; RawPcm: boolean = true);
    procedure Stop;
    procedure SetCompanionViews(Policy: LongInt);
    procedure Reconnect;
    procedure Tick;
    // Caller retains ownership. Protocol is set here, never by individual users.
    function Send(Message: TJSONObject): boolean;
    property Registered: boolean read FRegistered;
    property DisplayCode: UTF8String read FDisplayCode;
    property OnMessage: TRelayMessageEvent read FOnMessage write FOnMessage;
  end;

function NormalizeRelayHostUrl(const Url: string): string;

implementation

uses jsonparser, UCompanionViews, URemoteMicSlots;

function NormalizeRelayHostUrl(const Url: string): string;
var Address, Scheme, Query: string;
    Start, I: integer;
begin
  Result := Trim(Url);
  Scheme := LowerCase(Copy(Result, 1, 8));
  if Scheme = 'https://' then begin Scheme := 'wss://'; Start := 9; end
  else if Copy(Scheme, 1, 7) = 'http://' then begin Scheme := 'ws://'; Start := 8; end
  else Exit;
  Address := Copy(Result, Start, MaxInt);
  I := Pos('#', Address);
  if I > 0 then Delete(Address, I, MaxInt);
  Query := '';
  I := Pos('?', Address);
  if I > 0 then begin Query := Copy(Address, I, MaxInt); Delete(Address, I, MaxInt); end;
  I := Pos('/', Address);
  if I > 0 then Delete(Address, I, MaxInt);
  Result := Scheme + Address + '/ws/host' + Query;
end;

constructor TRemoteRelaySession.Create;
begin
  inherited;
  FSocket := TRemoteRelaySocket.Create;
  FViewsPolicy := AllCompanionViews;
end;

destructor TRemoteRelaySession.Destroy;
begin
  Stop;
  FSocket.Free;
  inherited;
end;

procedure TRemoteRelaySession.Start(const Url, LibraryPath, GameVersion: string; CaptureTimestamps,
  PhoneThreshold, PitchDebug, RawPcm: boolean);
begin
  Stop;
  FUrl := NormalizeRelayHostUrl(Url);
  FLibraryPath := LibraryPath;
  FGameVersion := GameVersion;
  FCaptureTimestamps := CaptureTimestamps;
  FPhoneThreshold := PhoneThreshold;
  FPitchDebug := PitchDebug;
  FRawPcm := RawPcm;
  FRunning := true;
  FRetryAt := 0;
end;

procedure TRemoteRelaySession.Stop;
begin
  FRunning := false;
  FRegistered := false;
  FHelloSent := false;
  FSocket.Close;
  FRoomId := '';
  FHostToken := '';
  FDisplayCode := '';
end;

procedure TRemoteRelaySession.Reconnect;
var Message: TJSONObject;
    WasRegistered: boolean;
begin
  WasRegistered := FRegistered;
  FRegistered := false;
  FHelloSent := false;
  FSocket.Close;
  FRetryAt := GetTickCount64 + 1000;
  // Preserve room credentials across transport interruptions. The service
  // creates a fresh room itself when the previous room has expired.
  if WasRegistered and Assigned(FOnMessage) then
  begin
    Message := TJSONObject.Create(['type', 'bridge.disconnected', 'protocol', 1]);
    try FOnMessage(Message); finally Message.Free; end;
  end;
end;

function TRemoteRelaySession.Send(Message: TJSONObject): boolean;
begin
  Message.Integers['protocol'] := 1;
  if (Copy(Message.Get('type', ''), 1, 13) = 'song.preview.') and
     (Copy(Message.Get('requestId', ''), 1, 5) = 'peer:') then
    Exit(FRunning and FSocket.MediaSend(UTF8String(Message.AsJSON)));
  Result := FRunning and FSocket.Send(UTF8String(Message.AsJSON));
end;

procedure TRemoteRelaySession.SetCompanionViews(Policy: LongInt);
begin
  if FViewsPolicy = Policy then Exit;
  FViewsPolicy := Policy;
  FViewsDirty := true;
end;

procedure TRemoteRelaySession.SendCompanionViews;
var Message: TJSONObject;
begin
  if not FRegistered or not FViewsDirty then Exit;
  Message := TJSONObject.Create(['type', 'host.views']);
  try
    Message.Add('companionViews', CompanionViewsJson(FViewsPolicy));
    if Send(Message) then FViewsDirty := false;
  finally Message.Free; end;
end;

procedure TRemoteRelaySession.Hello;
var Message: TJSONObject;
    Capabilities: TJSONArray;
begin
  // Advertise only implemented capabilities. Catalog/Party will be added as
  // their handlers move into the game; this session alone is not feature parity.
  Message := TJSONObject.Create(['type', 'host.hello', 'gameVersion', FGameVersion,
    'bridgeVersion', 'usce-native', 'maxPlayers', MaxPhoneMicSlots]);
  try
    Capabilities := TJSONArray.Create(['remoteControl', 'clockSync',
      'managedCompanionRolesV1', 'wideMicSlotsV1']);
    Message.Add('capabilities', Capabilities);
    Capabilities.Add('mediaCreditV1');
    if FSocket.MediaEnabled then Capabilities.Add('peerMediaV1');
    if FRawPcm then
    begin
      Capabilities.Add('p2pDataChannel');
      Capabilities.Add('rawPcmV1');
      Capabilities.Add('audioCalibrationV1');
      if FCaptureTimestamps then Capabilities.Add('captureTimestampsV1');
      if FPhoneThreshold then Capabilities.Add('phoneThresholdV1');
      if FPitchDebug then
      begin
        Capabilities.Add('pitchDebugV1');
        Capabilities.Add('pitchRecoveryV1');
      end;
    end;
    Message.Add('companionViews', CompanionViewsJson(FViewsPolicy));
    if (FViewsPolicy shr 3) = Ord(cvCatalog) then Message.Add('webApp', 'catalog');
    if FRoomId <> '' then
    begin
      Message.Add('roomId', string(FRoomId));
      Message.Add('hostToken', string(FHostToken));
    end;
    FHelloSent := Send(Message);
    if FHelloSent then FViewsDirty := false;
  finally Message.Free; end;
end;

procedure TRemoteRelaySession.Handle(Message: TJSONObject);
var Kind: string;
begin
  if Message.Get('protocol', 0) <> 1 then Exit;
  Kind := Message.Get('type', '');
  if (Kind = 'media.sealed') or
     ((Copy(Kind, 1, 4) = 'p2p.') and (Message.Get('purpose', '') = 'media')) then
  begin
    if FRegistered then FSocket.MediaSignal(UTF8String(Message.AsJSON));
    Exit;
  end;
  if (Kind = 'player.left') or (Kind = 'player.disconnected') then
    FSocket.MediaSignal(UTF8String(Message.AsJSON));
  if (Kind = 'room.created') or (Kind = 'room.resumed') then
  begin
    FRoomId := UTF8String(Message.Get('roomId', ''));
    FHostToken := UTF8String(Message.Get('hostToken', ''));
    FDisplayCode := UTF8String(Message.Get('displayCode', ''));
    FRegistered := (FRoomId <> '') and (FHostToken <> '') and (FDisplayCode <> '');
  end;
  if Assigned(FOnMessage) then FOnMessage(Message);
end;

procedure TRemoteRelaySession.Heartbeat;
var Now: QWord; Message: TJSONObject;
begin
  Now := GetTickCount64;
  if not FRegistered or (Now < FHeartbeatAt) then Exit;
  Message := TJSONObject.Create(['type', 'host.heartbeat']);
  try
    if Send(Message) then FHeartbeatAt := Now + 500;
  finally Message.Free; end;
end;

procedure TRemoteRelaySession.Tick;
var Now: QWord;
    Text: UTF8String;
    Data: TJSONData;
    ReceiveStarted: QWord;
    I: integer;
begin
  if not FRunning then Exit;
  Now := GetTickCount64;
  if FSocket.State >= 2 then
  begin
    if FHelloSent then Reconnect;
    if Now < FRetryAt then Exit;
    FRetryAt := Now + 1000;
    if not FSocket.Open(UTF8String(FUrl), FLibraryPath) then Exit;
    FOpenedAt := Now;
  end;
  if not FRegistered and (Now - FOpenedAt > 10000) then
  begin
    Reconnect;
    Exit;
  end;
  if FSocket.State <> 1 then Exit;
  if not FHelloSent then Hello;
  Heartbeat;
  SendCompanionViews;
  ReceiveStarted := GetTickCount64;
  for I := 1 to 128 do
  begin
    // A burst of expensive handlers cannot monopolize relay I/O or heartbeats.
    if GetTickCount64 - ReceiveStarted >= 20 then Break;
    if not FSocket.Receive(Text) then Break;
    Data := nil;
    try
      try
        Data := GetJSON(string(Text));
        if Data.JSONType = jtObject then Handle(TJSONObject(Data));
      except
        // Malformed relay JSON cannot unwind the game I/O loop.
      end;
    finally Data.Free; end;
  end;
  Heartbeat;
end;

end.
