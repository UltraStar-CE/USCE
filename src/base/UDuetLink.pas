unit UDuetLink;

{$mode delphi}

interface

type
  TDuetState = (dsOff, dsWaiting, dsPlaying, dsMismatch, dsOffline, dsStopped, dsFinished);
  TDuetSample = packed record
    TimeMs, Score, Tone: LongInt;
  end;

  // Linux proof of concept. One peer via loopback or an SSH forward.
  TDuetLink = class
  private
    Listener, Peer: LongInt;
    Host: boolean;
    Identity: string;
    State: TDuetState;
    Incoming: RawByteString;
    NextSend, Deadline: QWord;
    Pending: array[0..63] of TDuetSample;
    Count: integer;
    Current: TDuetSample;
    procedure Disconnect(Reason: TDuetState);
    procedure Send(const Line: RawByteString);
    procedure Receive(const Line: RawByteString);
  public
    constructor Create(IsHost: boolean; Port: Word; const SongID: string);
    destructor Destroy; override;
    procedure Pump(const Local: TDuetSample; PlayheadMs: LongInt);
    procedure Finish(const Local: TDuetSample; Aborted: boolean);
    function Caption: string;
    property Status: TDuetState read State;
    property Remote: TDuetSample read Current;
  end;

implementation

uses BaseUnix, Sockets, SysUtils;

constructor TDuetLink.Create(IsHost: boolean; Port: Word; const SongID: string);
var
  Addr: TInetSockAddr;
  One: LongInt;
begin
  inherited Create;
  Host := IsHost;
  Listener := -1;
  Peer := -1;
  Current.TimeMs := Low(LongInt);
  Current.Tone := Low(LongInt);
  State := dsWaiting;
  Identity := 'USCE1 ' + SongID;
  Deadline := GetTickCount64 + 60000;
  Addr := Default(TInetSockAddr);
  Addr.sin_family := AF_INET;
  Addr.sin_addr := StrToNetAddr('127.0.0.1');
  Addr.sin_port := htons(Port);
  if Host then
  begin
    Listener := fpSocket(AF_INET, SOCK_STREAM, 0);
    One := 1;
    if (Listener < 0) or
       (fpSetSockOpt(Listener, SOL_SOCKET, SO_REUSEADDR, @One, SizeOf(One)) <> 0) or
       (fpBind(Listener, @Addr, SizeOf(Addr)) <> 0) or
       (fpListen(Listener, 1) <> 0) or
       (fpFcntl(Listener, F_SETFL, O_NONBLOCK) < 0) then Disconnect(dsOffline);
  end
  else
  begin
    Peer := fpSocket(AF_INET, SOCK_STREAM, 0);
    if (Peer < 0) or (fpConnect(Peer, @Addr, SizeOf(Addr)) <> 0) then Disconnect(dsOffline)
    else Send(Identity);
  end;
end;

procedure TDuetLink.Disconnect(Reason: TDuetState);
begin
  if Listener >= 0 then fpClose(Listener);
  if Peer >= 0 then fpClose(Peer);
  Listener := -1;
  Peer := -1;
  State := Reason;
end;

destructor TDuetLink.Destroy;
begin
  Disconnect(dsOff);
  inherited Destroy;
end;

procedure TDuetLink.Send(const Line: RawByteString);
var Data: RawByteString;
begin
  Data := Line + #10;
  // Do not block playback on a slow peer or continue after a partial frame.
  if fpSend(Peer, @Data[1], Length(Data), MSG_DONTWAIT or MSG_NOSIGNAL) <> Length(Data) then
    Disconnect(dsOffline);
end;

procedure TDuetLink.Receive(const Line: RawByteString);
var
  Fields: TStringArray;
  S: TDuetSample;
begin
  if State = dsWaiting then
  begin
    if Line <> Identity then
    begin
      if Host then Send('MISMATCH');
      Disconnect(dsMismatch);
      Exit;
    end;
    State := dsPlaying;
    if Host then Send(Identity);
    Exit;
  end;
  if not Host and (Line = 'STOP') then
  begin
    Disconnect(dsStopped);
    Exit;
  end;
  Fields := string(Line).Split([' ']);
  if (Length(Fields) <> 4) or ((Fields[0] <> 'S') and (Fields[0] <> 'END')) or
    not TryStrToInt(Fields[1], S.TimeMs) or not TryStrToInt(Fields[2], S.Score) or
    not TryStrToInt(Fields[3], S.Tone) or (S.Score < 0) or (S.Score > 10000) then
  begin
    Disconnect(dsOffline);
    Exit;
  end;
  if Fields[0] = 'END' then
  begin
    Current := S;
    Disconnect(dsFinished);
    Exit;
  end;
  if (S.TimeMs < Current.TimeMs) or
     ((Count > 0) and (S.TimeMs < Pending[Count-1].TimeMs)) then Exit;
  if Count = Length(Pending) then Dec(Count);
  Pending[Count] := S;
  Inc(Count);
end;

function Packet(const Kind: string; const S: TDuetSample): string;
begin
  Result := Kind + ' ' + IntToStr(S.TimeMs) + ' ' + IntToStr(S.Score) + ' ' + IntToStr(S.Tone);
end;

procedure TDuetLink.Pump(const Local: TDuetSample; PlayheadMs: LongInt);
var
  Buf: array[0..511] of byte;
  N, EOL: integer;
  Chunk, Line: RawByteString;
  Tick: QWord;
begin
  if not (State in [dsWaiting, dsPlaying]) then Exit;
  Tick := GetTickCount64;
  if Tick >= Deadline then
  begin
    Disconnect(dsOffline);
    Exit;
  end;
  if Listener >= 0 then
  begin
    Peer := fpAccept(Listener, nil, nil);
    if Peer < 0 then Exit;
    fpClose(Listener);
    Listener := -1;
  end;
  N := fpRecv(Peer, @Buf[0], SizeOf(Buf), MSG_DONTWAIT);
  if (N = 0) or ((N < 0) and (fpGetErrno <> ESysEAGAIN)) then
  begin
    Disconnect(dsOffline);
    Exit;
  end;
  if N > 0 then
  begin
    SetString(Chunk, PAnsiChar(@Buf[0]), N);
    Incoming := Incoming + Chunk;
    repeat
      EOL := Pos(#10, Incoming);
      if EOL = 0 then Break;
      Line := Copy(Incoming, 1, EOL-1);
      Delete(Incoming, 1, EOL);
      Receive(Line);
      if State <> dsPlaying then Exit;
      Deadline := Tick + 5000;
    until false;
    if Length(Incoming) > 128 then Disconnect(dsOffline);
  end;
  if State <> dsPlaying then Exit;
  if Tick >= NextSend then
  begin
    Send(Packet('S', Local));
    NextSend := Tick + 50;
  end;
  while (Count > 0) and (Pending[0].TimeMs <= PlayheadMs) do
  begin
    Current := Pending[0];
    Dec(Count);
    if Count > 0 then Move(Pending[1], Pending[0], Count * SizeOf(Current));
  end;
end;

procedure TDuetLink.Finish(const Local: TDuetSample; Aborted: boolean);
begin
  if State <> dsPlaying then Exit;
  if Aborted and Host then Send('STOP') else Send(Packet('END', Local));
  Disconnect(dsFinished);
end;

function TDuetLink.Caption: string;
begin
  case State of
    dsWaiting: Result := 'Waiting for the other singer';
    dsMismatch: Result := 'Different chart or audio - playing locally';
    dsOffline: Result := 'Peer offline - playing locally';
    dsStopped: Result := 'Host stopped the song';
    dsPlaying, dsFinished:
      begin
        Result := 'Peer: ' + IntToStr(Current.Score);
        if Current.Tone <> Low(LongInt) then Result := Result + '   Pitch: ' + IntToStr(Current.Tone);
      end;
    else Result := '';
  end;
end;

end.
