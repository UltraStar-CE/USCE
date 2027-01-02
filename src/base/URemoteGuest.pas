unit URemoteGuest;

{$mode delphi}{$H+}

interface

uses SysUtils, fpjson, URemoteRelaySocket;

type
  TGuestPhase = (gpCode, gpConnecting, gpJoined, gpFailed);
  TRemoteGuest = class
  private
    Socket: TRemoteRelaySocket;
    SentJoin: boolean;
    PendingURL: UTF8String;
    LastBeat, Started, PageStarted: QWord;
    PlayerId, PlayerName, LibraryHash: UTF8String;
    CommandId, SongSeq, PageRequest: int64;
    CanBrowse, CanSelect, CanStart: boolean;
    Role: UTF8String;
    HostSelection, RequestedSong: integer;
    SelectRequest: int64;
    Offset, NextOffset, RequestedOffset, Total: integer;
    NoVisibleSongs: boolean;
    SongIds: array[0..4] of integer;
    procedure UpdateRole(M: TJSONObject);
    procedure RequestPage(Start: integer);
    procedure ReadPage(M: TJSONObject);
    procedure SendCommand(const Command: string; Args: TJSONObject);
    procedure Fail(const Reason: string = '');
    procedure UpdateGame(M: TJSONObject);
  protected
    function SendControl(const Packet: UTF8String): boolean; virtual;
  public
    Phase: TGuestPhase;
    ErrorKey, ErrorDetail: string;
    Code, Screen, Song, Lyrics, Scores, Roster: UTF8String;
    Controller, Paused, Disconnected: boolean;
    Titles: array[0..4] of UTF8String;
    Selected, Count: integer;
    function ReadyToStart: boolean;
    destructor Destroy; override;
    procedure Join(const HostURL, Name: UTF8String);
    procedure Poll;
    procedure Handle(const Packet: UTF8String);
    procedure Navigate(const Action: UTF8String);
  end;

function GuestURL(const Host: UTF8String): UTF8String;

implementation

uses Classes, jsonparser, StrUtils, URemoteRelaySession;

// The final native transport can wait for an outstanding DNS lookup during
// destruction. Hand off ownership only once the UI has stopped using it.
// A reconnect must wait asynchronously too: create takes the same native lock.
type
  TGuestClose = class(TThread)
    Transport: TRemoteRelaySocket;
    procedure Execute; override;
  end;

var Closing: TGuestClose;

procedure TGuestClose.Execute;
begin
  Transport.Free;
end;

procedure ReleaseSocket(var Socket: TRemoteRelaySocket);
begin
  if Socket = nil then Exit;
  FreeAndNil(Closing);
  Closing := TGuestClose.Create(true);
  Closing.Transport := Socket;
  Socket := nil;
  Closing.Start;
end;

function GuestURL(const Host: UTF8String): UTF8String;
var URL: string; I: integer;
begin
  Result := '';
  URL := NormalizeRelayHostUrl(Host);
  I := Pos('?', URL);
  if I > 0 then Delete(URL, I, MaxInt);
  if (StartsStr('wss://', URL) or StartsStr('ws://', URL)) and EndsStr('/ws/host', URL) then
    Result := Copy(URL, 1, Length(URL) - 4) + 'client';
end;

destructor TRemoteGuest.Destroy;
begin
  if (Phase = gpJoined) and Assigned(Socket) then
    Socket.Send('{"type":"client.leave","protocol":1}');
  ReleaseSocket(Socket);
  inherited;
end;

procedure TRemoteGuest.Fail(const Reason: string);
begin
  ErrorDetail := Reason;
  ErrorKey := 'REMOTE_FAILED';
  Role := '';
  HostSelection := -1;
  RequestedSong := -1;
  SelectRequest := 0;
  CanStart := false;
  PendingURL := '';
  ReleaseSocket(Socket);
  Count := 0;
  NoVisibleSongs := false;
  PageRequest := 0;
  LibraryHash := '';
  CanBrowse := false;
  CanSelect := false;
  Disconnected := Phase = gpJoined;
  Phase := gpFailed;
  Controller := false;
  PlayerId := '';
  Screen := '';
  Song := '';
  Lyrics := '';
  Scores := '';
  Roster := '';
  Paused := false;
  SongSeq := 0;
end;

procedure TRemoteGuest.Join(const HostURL, Name: UTF8String);
var URL: UTF8String;
begin
  Fail;
  Disconnected := false;
  URL := GuestURL(HostURL);
  if (URL = '') or (Length(Code) <> 4) then begin Fail('Invalid URL or code length'); Exit; end;
  PendingURL := URL;
  PlayerName := Name;
  SentJoin := false;
  Started := GetTickCount64;
  LastBeat := Started;
  Phase := gpConnecting;
end;

procedure TRemoteGuest.Poll;
var
  Packet: UTF8String;
  Hello: TJSONObject;
  I: integer;
begin
  if (Phase = gpConnecting) and (GetTickCount64 - Started > 12000) then
  begin
    Fail('Join timed out');
    Exit;
  end;
  if PendingURL <> '' then
  begin
    if Assigned(Closing) and not Closing.Finished then Exit;
    FreeAndNil(Closing);
    Socket := TRemoteRelaySocket.Create;
    if not Socket.Open(PendingURL, GetEnvironmentVariable('USCE_RAW_AUDIO_LIBRARY')) then
    begin
      Fail(Socket.LastError);
      if StartsStr('Cannot load native relay transport', ErrorDetail) then ErrorKey := 'REMOTE_NO_LIBRARY';
      Exit;
    end;
    PendingURL := '';
  end;
  if Socket = nil then Exit;
  case Socket.State of
    0: Exit;
    1: ;
    else begin Fail('Connection closed. ' + Socket.LastError); Exit; end;
  end;
  if not SentJoin then
  begin
    Hello := TJSONObject.Create(['type','client.join','protocol',1,'displayCode',Code,
      'companionView','full','followHostView',true,'useDefaultView',true,'name',PlayerName]);
    try SentJoin := Socket.Send(Hello.AsJSON); finally Hello.Free; end;
    if not SentJoin then Exit;
  end;
  for I := 1 to 32 do
  begin
    if not Socket.Receive(Packet) then Break;
    Handle(Packet);
    if Socket = nil then Exit;
  end;
  if (PageRequest <> 0) and (GetTickCount64 - PageStarted >= 12000) then
    PageRequest := 0;
  if (Phase = gpJoined) and (GetTickCount64 - LastBeat >= 5000) then
  begin
    LastBeat := GetTickCount64;
    if not Socket.Send('{"type":"client.heartbeat","protocol":1,"clientSendUs":' +
      IntToStr(LastBeat * 1000) + '}') then Fail;
  end;
end;

function TRemoteGuest.ReadyToStart: boolean;
begin
  Result := Controller and CanSelect and CanStart and (PageRequest = 0) and
    (Selected >= 0) and (Selected < Count) and (RequestedSong >= 0) and
    (RequestedSong = SongIds[Selected]) and (HostSelection = RequestedSong) and (SelectRequest = 0);
end;

procedure TRemoteGuest.Navigate(const Action: UTF8String);
begin
  if Phase <> gpJoined then Exit;
  // Do not navigate or confirm a stale row while the next page is in flight.
  if (Screen = 'song select') and (PageRequest <> 0) and
     ((Action = 'up') or (Action = 'down') or (Action = 'select')) then Exit;
  if (Screen = 'song select') and (Count > 0) then
  begin
    if Action = 'up' then
    begin
      if Selected > 0 then Dec(Selected)
      else if Offset >= Length(Titles) then RequestPage(Offset - Length(Titles));
      Exit;
    end;
    if Action = 'down' then
    begin
      if Selected < Count - 1 then Inc(Selected)
      else if NextOffset < Total then RequestPage(NextOffset);
      Exit;
    end;
    if (Action = 'select') and CanSelect and Controller and (SongIds[Selected] >= 0) then
    begin
      if ReadyToStart then
      begin
        RequestedSong := -1;
        SendCommand('song.start', TJSONObject.Create);
      end
      else
      begin
        RequestedSong := SongIds[Selected];
        SelectRequest := CommandId + 1;
        SendCommand('song.select', TJSONObject.Create(['songId', RequestedSong]));
      end;
      Exit;
    end;
  end;
  if Controller then SendCommand('menu.' + Action, TJSONObject.Create);
end;

procedure TRemoteGuest.RequestPage(Start: integer);
var Args: TJSONObject;
begin
  if not CanBrowse or NoVisibleSongs or (Screen <> 'song select') then Exit;
  RequestedSong := -1;
  PageStarted := GetTickCount64;
  PageRequest := CommandId + 1;
  RequestedOffset := Start;
  Args := TJSONObject.Create(['offset', Start, 'limit', Length(Titles)]);
  if LibraryHash <> '' then Args.Add('snapshotId', LibraryHash);
  SendCommand('song.list', Args);
end;

function TRemoteGuest.SendControl(const Packet: UTF8String): boolean;
begin
  Result := Assigned(Socket) and Socket.Send(Packet);
end;

procedure TRemoteGuest.SendCommand(const Command: string; Args: TJSONObject);
var Request: TJSONObject;
begin
  Inc(CommandId);
  Request := TJSONObject.Create(['type','control.command','protocol',1,
    'commandId',CommandId,'command',Command,'args',Args]);
  try
    if not SendControl(Request.AsJSON) then Fail;
  finally Request.Free; end;
end;

function Caption(M: TJSONObject; const Key: string): UTF8String;
var I: integer;
begin
  Result := M.Get(Key, '');
  if Length(Result) > 512 then Exit('');
  for I := 1 to Length(Result) do
    if Result[I] < ' ' then Result[I] := ' ';
end;

function SongName(M: TJSONObject): UTF8String;
begin
  Result := Caption(M, 'title');
  if (Result <> '') and (Caption(M, 'artist') <> '') then
    Result := Caption(M, 'artist') + ' - ' + Result;
end;

procedure TRemoteGuest.ReadPage(M: TJSONObject);
var
  Page: TJSONObject;
  Items: TJSONArray;
  I, Start, Visible, SongId, PageTotal: integer;
  GoingBack: boolean;
begin
  if (PageRequest = 0) or (M.Get('commandId', int64(-1)) <> PageRequest) then Exit;
  PageRequest := 0;
  if Screen <> 'song select' then Exit;
  if not M.Get('accepted', false) then
  begin
    if (LibraryHash <> '') and (M.Get('reason', '') = 'snapshot_changed') then
    begin
      Count := 0;
      LibraryHash := '';
      RequestPage(0);
    end;
    Exit;
  end;
  Page := M.Get('data', TJSONObject(nil));
  if Page = nil then Exit;
  Items := Page.Get('songs', TJSONArray(nil));
  if (Items = nil) or (Items.Count > Length(Titles)) then Exit;
  Start := Page.Get('offset', -1);
  PageTotal := Page.Get('total', 0);
  if (Start <> RequestedOffset) or (Start < 0) or (Start > MaxInt - Length(Titles)) then Exit;
  LibraryHash := Page.Get('snapshotId', string(LibraryHash));
  GoingBack := (Count > 0) and (Start < Offset);
  Visible := 0;
  for I := 0 to Items.Count - 1 do
  begin
    if Items.Items[I].JSONType <> jtObject then Continue;
    SongId := Items.Objects[I].Get('songId', -1);
    if (SongId < 0) or not Items.Objects[I].Get('visible', true) then Continue;
    Titles[Visible] := SongName(Items.Objects[I]);
    SongIds[Visible] := SongId;
    Inc(Visible);
  end;
  // Offsets belong to the unfiltered catalog. Keep the current selection
  // until a page with playable songs arrives, even across fully hidden pages.
  if Visible = 0 then
  begin
    if GoingBack then
    begin
      if Start >= Length(Titles) then RequestPage(Start - Length(Titles))
      else Offset := 0;
    end
    else if (Items.Count > 0) and (Start + Items.Count < PageTotal) then
      RequestPage(Start + Items.Count)
    else if Count = 0 then NoVisibleSongs := true
    else Total := NextOffset;
    Exit;
  end;
  Offset := Start;
  NextOffset := Start + Items.Count;
  Total := PageTotal;
  Count := Visible;
  if GoingBack then Selected := Count - 1 else Selected := 0;
end;

function Rows(M: TJSONObject; const Key, Field: string): UTF8String;
var A: TJSONArray; P: TJSONObject; I: integer; LabelText: UTF8String;
begin
  Result := '';
  A := M.Get(Key, TJSONArray(nil));
  if A = nil then Exit;
  for I := 0 to A.Count - 1 do
  begin
    if (I >= 24) or (A.Items[I].JSONType <> jtObject) then Break;
    P := A.Objects[I];
    LabelText := Caption(P, 'name');
    if Field <> '' then
    begin
      if LabelText = '' then LabelText := 'P' + IntToStr(P.Get('slot', I + 1));
      LabelText := LabelText + '  ' + IntToStr(P.Get(Field, 0));
    end;
    if LabelText = '' then Continue;
    if Result <> '' then Result := Result + '     ';
    Result := Result + LabelText;
  end;
end;

procedure TRemoteGuest.UpdateRole(M: TJSONObject);
begin
  Role := M.Get('role', string(Role));
  if Role <> '' then Controller := Role = 'controller'
  else if M.IndexOfName('controllerPlayerId') >= 0 then
    Controller := (PlayerId <> '') and (M.Get('controllerPlayerId', '') = PlayerId);
  if not Controller then RequestedSong := -1;
end;

procedure TRemoteGuest.UpdateGame(M: TJSONObject);
var Players: TJSONArray; I: integer; Seq: int64;
begin
  UpdateRole(M);
  Players := M.Get('players', TJSONArray(nil));
  if Players <> nil then
    for I := 0 to Players.Count - 1 do
      if (Players.Items[I].JSONType = jtObject) and (Players.Objects[I].Get('playerId', '') = PlayerId) then
      begin
        UpdateRole(Players.Objects[I]);
        Break;
      end;
  Screen := StringReplace(Caption(M, 'state'), '_', ' ', [rfReplaceAll]);
  Roster := Rows(M, 'players', '');
  if Screen <> 'song select' then
  begin
    RequestedSong := -1;
    HostSelection := -1;
    Count := 0;
    NoVisibleSongs := false;
    PageRequest := 0;
  end
  else if (Count = 0) and (PageRequest = 0) then RequestPage(0);
  Seq := M.Get('songSeq', int64(0));
  // A joining guest may only receive the latest pause, resume or seek clock.
  if (Seq > 0) and ((Screen = 'singing') or (Screen = 'paused')) then
  begin
    if Seq <> SongSeq then
    begin
      Song := '';
      Scores := '';
      Lyrics := '';
      SongSeq := Seq;
    end;
    Paused := Screen = 'paused';
  end
  else if (Seq = 0) and (Screen <> 'results') then
  begin
    if Screen <> 'song select' then Song := '';
    Scores := '';
    Lyrics := '';
    SongSeq := 0;
    Paused := false;
  end;
end;

procedure TRemoteGuest.Handle(const Packet: UTF8String);
var
  Data: TJSONData;
  M, Nested: TJSONObject;
  Tracks, Results: TJSONArray;
  I: integer;
  Kind: string;
  Seq: int64;
begin
  Data := nil;
  try
    try
      Data := GetJSON(Packet);
      if (Data = nil) or (Data.JSONType <> jtObject) then Exit;
      M := TJSONObject(Data);
      Kind := M.Get('type', '');
      if (Kind = 'join.use_default') and (Phase = gpConnecting) then
      begin
        Fail(Kind);
        ErrorKey := 'REMOTE_VIEW_UNAVAILABLE';
        Exit;
      end;
      if (Kind = 'host.disconnected') or (Kind = 'room.closed') or
        ((Kind = 'error') and (Phase = gpConnecting)) then
      begin Fail(Kind + ' ' + Caption(M, 'code')); Exit; end;
      if (Kind = 'client.joined') and (Phase = gpConnecting) then
      begin
        PlayerId := M.Get('playerId', '');
        if PlayerId = '' then begin Fail; Exit; end;
        Phase := gpJoined;
        Nested := M.Get('gameState', TJSONObject(nil));
        if Nested <> nil then UpdateGame(Nested);
        UpdateRole(M);
        Exit;
      end;
      if Phase <> gpJoined then Exit;
      Seq := M.Get('songSeq', int64(0));
      if Kind = 'player.assigned' then
      begin
        if M.Get('playerId', '') = PlayerId then UpdateRole(M);
      end
      else if Kind = 'ack' then
      begin
        if (SelectRequest <> 0) and (M.Get('commandId', int64(-1)) = SelectRequest) then
        begin
          SelectRequest := 0;
          if not M.Get('accepted', false) then RequestedSong := -1;
        end;
        ReadPage(M);
      end
      else if Kind = 'api.state' then
      begin
        Tracks := M.Get('apiCapabilities', TJSONArray(nil));
        if Tracks = nil then Exit;
        CanBrowse := false;
        CanSelect := false;
        CanStart := false;
        for I := 0 to Tracks.Count - 1 do
          if Tracks.Items[I].JSONType = jtString then
          begin
            if Tracks.Strings[I] = 'song.list' then CanBrowse := true;
            if Tracks.Strings[I] = 'song.start' then CanStart := true;
            if Tracks.Strings[I] = 'song.select' then CanSelect := true;
          end;
        if not CanBrowse or (LibraryHash <> M.Get('libraryHash', '')) then
        begin
          LibraryHash := M.Get('libraryHash', '');
          PageRequest := 0;
          Count := 0;
          NoVisibleSongs := false;
        end;
        if (Count = 0) and (PageRequest = 0) then RequestPage(0);
      end
      else if Kind = 'game.state' then UpdateGame(M)
      else if Kind = 'song.select.state' then
      begin
        // A category list has no song rows. Don't scan the entire library
        // before letting the controller open a category with menu.select.
        Results := M.Get('results', TJSONArray(nil));
        if (Screen = 'song select') and (Results <> nil) then
        begin
          NoVisibleSongs := Results.Count = 0;
          if NoVisibleSongs then
          begin
            Count := 0;
            PageRequest := 0;
            RequestedSong := -1;
          end
          else if (Count = 0) and (PageRequest = 0) then RequestPage(0);
        end;
        HostSelection := M.Get('selectedSongId', -1);
        if (SelectRequest = 0) and (HostSelection <> RequestedSong) then RequestedSong := -1;
        Nested := M.Get('currentSong', TJSONObject(nil));
        if (Nested <> nil) and (SongSeq = 0) then Song := SongName(Nested);
      end
      else if Kind = 'screen.info' then
      begin
        Song := SongName(M);
        Scores := Rows(M, 'entries', 'score');
        Lyrics := '';
      end
      else if Kind = 'song.started' then
      begin
        Count := 0;
        PageRequest := 0;
        SongSeq := Seq;
        Song := SongName(M);
        Scores := '';
        Lyrics := '';
        Paused := false;
      end
      else if (Seq > 0) and (Seq = SongSeq) then
      begin
        if Kind = 'song.lyrics' then
        begin
          Lyrics := '';
          Tracks := M.Get('tracks', TJSONArray(nil));
          if (Tracks <> nil) and (Tracks.Count > 0) and (Tracks.Items[0].JSONType = jtObject) then
            Lyrics := Caption(Tracks.Objects[0], 'text');
        end
        else if Kind = 'score.snapshot' then Scores := Rows(M, 'players', 'scoreTotal')
        else if Kind = 'song.paused' then Paused := true
        else if Kind = 'song.resumed' then Paused := false
        else if Kind = 'song.ended' then
        begin Lyrics := ''; Paused := false; SongSeq := 0; end;
      end;
    except
      on E: EJSONParser do Fail;
      on E: EJSON do Fail;
      on E: EConvertError do Fail;
      on E: ERangeError do Fail;
    end;
  finally Data.Free; end;
end;

finalization
  Closing.Free;
end.
