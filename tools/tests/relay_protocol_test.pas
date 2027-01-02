program relay_protocol_test;
{$MODE Delphi}{$H+}{$ASSERTIONS ON}
uses {$IFDEF UNIX}cthreads, BaseUnix, FPImage, FPWriteJPEG,{$ENDIF}
  Classes, SysUtils, base64, fpjson, jsonparser, URemoteRelayProtocol, UPhoneAudioSnapshot;
type
  TProbe = class
    Sent, Received: TJSONArray;
    constructor Create;
    destructor Destroy; override;
    function Send(Message: TJSONObject): boolean;
    procedure Receive(Message: TJSONObject);
    function Last: TJSONObject;
  end;
constructor TProbe.Create;
begin inherited; Sent := TJSONArray.Create; Received := TJSONArray.Create; end;
destructor TProbe.Destroy;
begin Sent.Free; Received.Free; inherited; end;
function TProbe.Send(Message: TJSONObject): boolean;
begin Sent.Add(Message.Clone); Result := true; end;
procedure TProbe.Receive(Message: TJSONObject);
begin Received.Add(Message.Clone); end;
function TProbe.Last: TJSONObject;
begin Result := TJSONObject(Received.Items[Received.Count-1]); end;
var ClockUs: int64 = 123456789;
function TestClock: int64;
begin Result := ClockUs; end;
var Adapter: TRemoteRelayProtocol;
    Probe: TProbe;
    Data: TJSONData;
    I, Before: integer;
    CatalogId, MediaPath: string; FileStream: TFileStream; Payload: RawByteString; Snapshot: TJSONObject;

procedure Relay(const Text: string);
begin
  Data := GetJSON(Text);
  try Adapter.FromRelay(TJSONObject(Data)); finally Data.Free; end;
end;
procedure Game(const Text: string);
begin
  Data := GetJSON(Text);
  try Assert(Adapter.FromGame(TJSONObject(Data))); finally Data.Free; end;
end;

procedure CheckPausedCredit;
var First: integer;
begin
  Relay('{"type":"song.preview.request","songId":7,"requestId":"peer:8:radio","purpose":"game-audio","audioSource":"audio","songSeq":22}');
  Relay('{"type":"song.preview.request","songId":7,"requestId":"peer:8:sample","purpose":"song-preview"}');
  Relay('{"type":"song.preview.request","songId":7,"requestId":"relay","purpose":"game-audio","creditEnabled":true}');
  Relay('{"type":"song.preview.request","requestId":"peer:8:page","purpose":"song-list","limit":10}');
  for First := 1 to 4 do Adapter.TickMedia;
  First := Probe.Sent.Count;
  Inc(ClockUs, 45000000);
  Adapter.TickMedia;
  Adapter.TickMedia;
  Assert(Probe.Sent.Count = First, 'Buffered direct audio must wait without sending or failing');
  Adapter.TickMedia;
  Adapter.TickMedia;
  Assert(Probe.Sent.Count = First + 2);
  Assert(Probe.Sent.Objects[First].Get('type', '') = 'song.preview.error');
  Assert(Probe.Sent.Objects[First].Get('requestId', '') = 'relay');
  Assert(Probe.Sent.Objects[First+1].Get('type', '') = 'song.preview.error');
  Assert(Probe.Sent.Objects[First+1].Get('requestId', '') = 'peer:8:page');
  Relay('{"type":"song.preview.cancel","requestId":"peer:8:sample"}');
  Relay('{"type":"song.preview.credit","requestId":"peer:8:radio","bytes":10}');
  Adapter.TickMedia;
  Assert(DecodeStringBase64(Probe.Sent.Objects[First+2].Get('data', '')) = 'abcdefghij');
  Adapter.TickMedia;
  Assert(Probe.Sent.Objects[First+3].Get('type', '') = 'song.preview.end');
end;

procedure CheckMediaCapacity;
var J, K, First: integer;
  procedure Request(const Id, Purpose: string);
  begin
    Relay('{"type":"song.preview.request","songId":7,"requestId":"' + Id + '","purpose":"' + Purpose + '"}');
  end;
  procedure Live(const Id, Source: string);
  begin
    Relay('{"type":"song.preview.request","songId":7,"songSeq":22,"requestId":"' + Id +
      '","purpose":"game-audio","audioSource":"' + Source + '"}');
  end;
  procedure Cancel(const Id: string);
  begin
    Relay('{"type":"song.preview.cancel","requestId":"' + Id + '"}');
  end;
begin
  First := Probe.Sent.Count;
  for J := 1 to 2 do Request('peer:1:' + IntToStr(J), 'song-preview');
  Request('peer:1:blocked', 'song-list');
  Assert(Probe.Sent.Count = First + 1);
  Assert(Probe.Sent.Objects[First].Get('type', '') = 'song.preview.error');
  Inc(First);
  // Similar serials must still get separate quotas.
  for J := 1 to 2 do Request('peer:10:' + IntToStr(J), 'song-preview');
  Request('relay1', 'song-preview');
  Request('relay2', 'song-preview');
  Request('relay3', 'song-preview');
  Assert(Probe.Sent.Count = First);
  Request('peer:2:blocked', 'song-preview');
  Request('relayBlocked', 'song-preview');
  Assert(Probe.Sent.Count = First + 2);
  Request('peer:2:no-source', 'game-audio');
  Assert(Probe.Sent.Count = First + 3, 'Unverified audio used a reserved slot');
  Live('audio', 'audio');
  Live('instrumental', 'instrumental');
  Live('peer:1:audio', 'audio');
  Live('peer:1:instrumental', 'instrumental');
  Assert(Probe.Sent.Count = First + 3);
  for J := 1 to 2 do
  begin
    Cancel('peer:1:' + IntToStr(J));
    Cancel('peer:10:' + IntToStr(J));
  end;
  Cancel('relay1');
  Cancel('relay2');
  Cancel('relay3');
  Cancel('audio');
  Cancel('instrumental');
  Cancel('peer:1:audio');
  Cancel('peer:1:instrumental');

  Request('peer:2:legacy', 'game-audio');
  Adapter.TickMedia;
  Inc(ClockUs, 45000000);
  Adapter.TickMedia;
  Assert(Probe.Sent.Objects[Probe.Sent.Count-1].Get('type', '') = 'song.preview.error',
    'Unverified audio never expired');

  // Credit-starved previews can wait until a different request needs a slot.
  for J := 1 to 4 do
  begin
    Request('peer:' + IntToStr((J+1) div 2) + ':p' + IntToStr(J), 'song-preview');
    for K := 1 to J do Adapter.TickMedia;
    Inc(ClockUs, 1000000);
  end;
  Inc(ClockUs, 600000000);
  First := Probe.Sent.Count;
  Request('peer:3:page', 'song-list');
  Assert(Probe.Sent.Count = First + 1);
  Assert(Probe.Sent.Objects[First].Get('requestId', '') = 'peer:1:p1', 'Expected oldest preview');
  Assert(Probe.Sent.Objects[First].Get('type', '') = 'song.preview.error');
  Request('peer:2:page', 'song-list');
  Assert(Probe.Sent.Count = First + 2);
  Assert(Probe.Sent.Objects[First+1].Get('requestId', '') = 'peer:2:page', 'Catalog interrupted own playback');
  Cancel('peer:1:p2');
  Cancel('peer:2:p3');
  Cancel('peer:2:p4');
  Adapter.TickMedia;
  Assert(Probe.Sent.Objects[First+2].Get('requestId', '') = 'peer:3:page');
  Cancel('peer:3:page');

  // Buffered playback can spend more than 30 seconds without credit.
  Request('peer:1:playing', 'song-preview');
  Adapter.TickMedia;
  Inc(ClockUs, 31000000);
  Request('peer:1:a', 'song-list');
  Request('peer:1:b', 'song-list');
  Assert(Probe.Sent.Objects[Probe.Sent.Count-1].Get('requestId', '') = 'peer:1:b');
  Assert(Probe.Sent.Objects[Probe.Sent.Count-1].Get('type', '') = 'song.preview.error');
  Cancel('peer:1:a');
  Relay('{"type":"song.preview.credit","requestId":"peer:1:playing","bytes":32768}');
  Adapter.TickMedia;
  Assert(Probe.Sent.Objects[Probe.Sent.Count-1].Get('type', '') = 'song.preview.chunk',
    'Buffered preview could not resume');
  Cancel('peer:1:playing');
end;

{$IFDEF UNIX}
procedure CheckCoverCancellation;
var
  Pipe, Path: string;
  Cover: TFPMemoryImage;
  Writer: TFPWriterJPEG;
  Songs: TJSONArray;
  First, FD: integer;
  Deadline: QWord;
begin
  // A FIFO holds the worker in open until the test releases it. Cancelling
  // must return immediately so the relay can answer pings before that.
  Path := GetTempFileName;
  DeleteFile(Path);
  Pipe := Path + '-blocked.jpg';
  Path := Path + '.jpg';
  Assert(fpMkFifo(Pipe, &600) = 0);
  Cover := TFPMemoryImage.Create(16, 16);
  Writer := TFPWriterJPEG.Create;
  try
    Cover.SaveToFile(Path, Writer);
    Songs := TJSONArray.Create;
    try
      Songs.Add(TJSONObject.Create(['songId', 1, 'coverPath', Pipe]));
      Songs.Add(TJSONObject.Create(['songId', 2, 'coverPath', Path]));
      Adapter.MediaSources.Replace(Songs);
    finally Songs.Free; end;
    Relay('{"type":"song.preview.request","songId":1,"requestId":"old","purpose":"cover"}');
    Adapter.TickMedia;
    Relay('{"type":"song.preview.cancel","requestId":"old"}');
    First := Probe.Sent.Count;
    Relay('{"type":"song.preview.request","songId":2,"requestId":"new","purpose":"cover"}');
    Adapter.TickMedia;
    Assert(Probe.Sent.Count = First);
    Relay('{"type":"clock.sync.ping","playerId":"test"}');
    Assert(Probe.Sent.Objects[First].Get('type', '') = 'clock.sync.pong');
    FD := fpOpen(Pipe, O_WrOnly);
    Assert(FD >= 0);
    fpClose(FD);
    Deadline := GetTickCount64 + 3000;
    repeat
      Adapter.TickMedia;
      Sleep(1);
    until (Probe.Sent.Count > First + 1) or (GetTickCount64 > Deadline);
    Assert(Probe.Sent.Count = First + 2);
    Assert(Probe.Sent.Objects[First + 1].Get('requestId', '') = 'new');
    Assert(Probe.Sent.Objects[First + 1].Get('statusCode', 0) = 200);
    Relay('{"type":"song.preview.cancel","requestId":"new"}');
  finally
    Writer.Free;
    Cover.Free;
    DeleteFile(Pipe);
    DeleteFile(Path);
  end;
end;
{$ENDIF}

procedure CheckLiveAudio;
var
  Instrumental: string;
  Start: TJSONObject;
  Stream: TFileStream;
  Bytes: RawByteString;
  First, I, J: integer;

  procedure CheckTerminals(Seq, Offset: integer);
  var K: integer; Reply: TJSONObject; Pending: TStringList;
  begin
    Pending := TStringList.Create;
    try
      for K := Offset to Probe.Sent.Count - 1 do
      begin
        Reply := Probe.Sent.Objects[K];
        if Reply.Get('type', '') = 'song.preview.error' then
          Pending.Add(Reply.Get('requestId', ''));
      end;
      Assert(Pending.Count = 16, 'Native live slots not released');
      for K := 1 to 16 do
        Assert(Pending.IndexOf('peer:' + IntToStr((K+3) div 4) +
          ':live' + IntToStr(Seq) + '-' + IntToStr(K)) >= 0, 'Wrong native live slot released');
    finally Pending.Free; end;
  end;

  procedure Request(Seq, Song: integer; const Source, Expected: string);
  begin
    Relay('{"type":"song.preview.request","purpose":"game-audio","requestId":"live","songId":' +
      IntToStr(Song) + ',"songSeq":' + IntToStr(Seq) + ',"audioSource":"' + Source + '"}');
    if Expected = '' then
    begin
      Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('type', '') = 'song.preview.error');
      Exit;
    end;
    Adapter.TickMedia;
    Adapter.TickMedia;
    Assert(DecodeStringBase64(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('data', '')) = Expected);
    Adapter.TickMedia;
  end;
begin
  Instrumental := GetTempFileName;
  try
    Stream := TFileStream.Create(Instrumental, fmCreate);
    Bytes := 'backing';
    try Stream.WriteBuffer(Bytes[1], Length(Bytes)); finally Stream.Free; end;
    First := Probe.Sent.Count;
    Start := TJSONObject.Create(['type', 'song.started', 'songId', 7, 'songSeq', 22,
      'audioSource', 'audio', 'vocalsPercent', 100, 'audioPath', MediaPath, 'instrumentalPath', Instrumental]);
    try Assert(Adapter.FromGame(Start)); finally Start.Free; end;
    Game('{"type":"score.snapshot","songSeq":22,"audioSource":"instrumental","vocalsPercent":43,"players":[]}');
    Relay('{"type":"song.state.request"}');
    for J := First to Probe.Sent.Count - 1 do
    begin
      Assert(Probe.Sent.Items[J].FindPath('audioPath') = nil);
      Assert(Probe.Sent.Items[J].FindPath('instrumentalPath') = nil);
    end;
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('audioSource', '') = 'instrumental');
    Game('{"type":"song.position","songSeq":22,"mediaStartUs":7500000}');
    Relay('{"type":"bridge.disconnected"}');
    First := Probe.Sent.Count;
    Relay('{"type":"room.resumed","roomId":"room","displayCode":"TEST","hostToken":"private"}');
    Start := nil;
    for J := First to Probe.Sent.Count - 1 do
      if TJSONObject(Probe.Sent.Items[J]).Get('type', '') = 'song.started' then
        Start := TJSONObject(Probe.Sent.Items[J]);
    Assert(Assigned(Start));
    Assert(Start.Get('audioSource', '') = 'instrumental');
    Assert(Start.Get('vocalsPercent', -1) = 43);
    Assert(Start.Get('songId', -1) = 7);
    Assert(Start.Get('mediaStartUs', int64(0)) = 7500000);
    Request(22, 7, 'instrumental', 'backing');
    Request(22, 7, 'audio', 'abcdefghij');
    CheckPausedCredit;
    CheckMediaCapacity;
    Request(21, 7, 'instrumental', '');
    Request(22, 8, 'audio', '');
    Request(22, 7, 'unknown', '');
    Game('{"type":"song.ended","songSeq":22}');
    Request(22, 7, 'audio', '');
    // Live audio can pause indefinitely, but only for the current song.
    for J := 23 to 25 do
    begin
      First := Probe.Sent.Count;
      Start := TJSONObject.Create(['type', 'song.started', 'songId', 7, 'songSeq', J,
        'audioPath', MediaPath]);
      try Assert(Adapter.FromGame(Start)); finally Start.Free; end;
      if J = 24 then CheckTerminals(J-1, First);
      First := Probe.Sent.Count;
      for I := 1 to 16 do
        Relay('{"type":"song.preview.request","purpose":"game-audio","audioSource":"audio",' +
          '"songId":7,"songSeq":' + IntToStr(J) + ',"requestId":"peer:' + IntToStr((I+3) div 4) +
          ':live' + IntToStr(J) + '-' + IntToStr(I) + '"}');
      Assert(Probe.Sent.Count = First, 'Previous song held live slots');
      if J = 23 then Continue;
      if J = 24 then Game('{"type":"audio.stop"}')
      else Game('{"type":"song.ended","songSeq":' + IntToStr(J) + '}');
      CheckTerminals(J, First);
      First := Probe.Sent.Count;
      Relay('{"type":"song.preview.request","purpose":"song-list","requestId":"peer:5:list"}');
      Assert(Probe.Sent.Count = First, 'Stopped song held live slots');
      Relay('{"type":"song.preview.cancel","requestId":"peer:5:list"}');
    end;
  finally DeleteFile(Instrumental); end;
end;

procedure CheckLargeRoom;
var
  Roster: TJSONObject;
  Players: TJSONArray;
  Owners: TPhoneSnapshotOwners;
  I: integer;
  Lane: TJSONData;
begin
  Roster := TJSONObject.Create(['type', 'remote.players.snapshot']);
  try
    Players := TJSONArray.Create;
    Roster.Add('players', Players);
    for I := 1 to 574 do
      Players.Add(TJSONObject.Create(['playerId', IntToStr(I), 'slot', 0,
        'name', StringOfChar('x', 240)]));
    Players.Add(TJSONObject.Create(['playerId', 'old', 'slot', 1, 'connected', false]));
    Players.Add(TJSONObject.Create(['playerId', 'last', 'slot', 24, 'role', 'singer']));
    Assert(Length(Roster.AsJSON) > 128 * 1024);
    Adapter.FromRelay(Roster);
    Relay('{"type":"settings.update","playerId":"last"}');
    Assert(Probe.Last.Get('slot', 0) = 24, 'Last participant keeps its mic');
    Assert(ReadPhoneSnapshot(Roster, Owners));
    Assert((Owners[0] = '') and (Owners[23] = 'last'));
    Lane := GetJSON(PhoneLaneSnapshot(Owners[23]));
    try
      Assert(Length(Lane.AsJSON) < 256);
      Assert(TJSONObject(Lane).Arrays['players'].Objects[0].Get('slot', 0) = 1);
      Assert(TJSONObject(Lane).Arrays['players'].Objects[0].Get('playerId', '') = 'last');
    finally Lane.Free; end;
    Players.Clear;
    Assert(ReadPhoneSnapshot(Roster, Owners));
    Lane := GetJSON(PhoneLaneSnapshot(Owners[23]));
    try Assert(TJSONObject(Lane).Arrays['players'].Count = 0);
    finally Lane.Free; end;
  finally Roster.Free; end;
end;

procedure VerifyLyricLine(LineIndex: integer; const Text: UTF8String; Concealed: boolean);
var
  Notes: TRemoteLyricNotes;
  Event, Outgoing, Track: TJSONObject;
  Tracks: TJSONArray;
  I: integer;
begin
  SetLength(Notes, 2);
  Notes[0].Text := 'first "part"';
  Notes[0].StartUs := 1100000;
  Notes[0].EndUs := 1300000;
  Notes[0].Pitched := true;
  Notes[1].Text := 'second part';
  Notes[1].StartUs := 1300000;
  Notes[1].EndUs := 1400000;
  Notes[1].Pitched := false;
  Event := TJSONObject.Create(['type', 'song.lyrics', 'songSeq', 1, 'mediaStartUs', 2000000]);
  try
    Tracks := TJSONArray.Create;
    Event.Add('tracks', Tracks);
    Tracks.Add(RemoteLyricTrack(0, LineIndex, 2100000, Text, Notes, Concealed));
    Game(Event.AsJSON);
  finally
    Event.Free;
  end;
  Outgoing := TJSONObject(Probe.Sent.Items[Probe.Sent.Count - 1]);
  Assert(Outgoing.Get('type', '') = 'song.lyrics');
  Assert(Outgoing.Get('songSeq', 0) = 1);
  Assert(Outgoing.Get('mediaStartUs', int64(0)) = 2000000);
  Track := Outgoing.Arrays['tracks'].Objects[0];
  Assert(Track.Get('track', -1) = 0);
  Assert(Track.Get('line', -1) = LineIndex);
  Assert(Track.Get('restUntilUs', int64(0)) = 2100000);
  Assert(Track.Arrays['notes'].Count = Length(Notes));
  if Concealed then
    Assert(Track.Get('text', 'missing') = '', 'Hidden current line must carry no lyric text')
  else
    Assert(Track.Get('text', 'missing') = Text, 'Ordinary lyrics must remain visible');
  for I := 0 to High(Notes) do
    with Track.Arrays['notes'].Objects[I] do
    begin
      if Concealed then
        Assert(Get('text', 'missing') = '', 'Hidden note must carry no syllable text')
      else
        Assert(Get('text', 'missing') = Notes[I].Text);
      Assert(Get('startUs', int64(0)) = Notes[I].StartUs);
      Assert(Get('endUs', int64(0)) = Notes[I].EndUs);
      Assert(Find('pitched') <> nil);
      Assert(Get('pitched', not Notes[I].Pitched) = Notes[I].Pitched);
    end;
end;

begin
  Adapter := TRemoteRelayProtocol.Create;
  Probe := TProbe.Create;
  try
    Adapter.OnSend := Probe.Send;
    Adapter.OnGame := Probe.Receive;
    Adapter.Clock := TestClock;
    Game('{"type":"song.library","library":[{"songId":3,"title":"Startup song","audioPath":"private.wav"}],"playlists":[{"index":0,"name":"Startup list","size":0}],"playlistItems":[]}');
    Assert(Adapter.Songs.Count = 1, 'Generic API must be ready without opening song selection');
    Assert(Probe.Sent.Count = 0, 'Private library snapshots must never be broadcast');
    Game('{"type":"game.state","state":"player_setup","songSeq":0}');
    Assert(Probe.Sent.Count = 0, 'Disconnected state must wait for registration');
    Relay('{"type":"room.created","roomId":"room","displayCode":"TEST","hostToken":"private"}');
    Assert(Probe.Last.Find('hostToken') = nil, 'Credentials must stay in session');
    Assert(TJSONObject(Probe.Sent.Items[0]).Get('state', '') = 'player_setup');
    Relay('{"type":"player.joined","playerId":"phone","name":"Daniel","slot":1,"difficulty":2,"avatarFile":"phone.jpg","role":"controller"}');
    Relay('{"type":"control.command","playerId":"phone","commandId":40,"command":"song.list","args":{"offset":0,"limit":10}}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('accepted', false));
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Objects['data'].Arrays['songs'].Objects[0].Get('title', '') = 'Startup song',
      'Queries before song selection must return the startup snapshot');
    Assert(Pos('private.wav', Probe.Sent.AsJSON) = 0, 'Startup paths must not leave the game');
    Relay('{"type":"song.preview.request","requestId":"peer:1:list","purpose":"song-list","offset":0,"limit":10}');
    Adapter.TickMedia;
    Assert(Probe.Sent.Objects[Probe.Sent.Count - 1].Get('contentType','') = 'application/json');
    Relay('{"type":"song.preview.credit","requestId":"peer:1:list","bytes":131072}');
    Adapter.TickMedia;
    Assert(Pos('Startup song', DecodeStringBase64(Probe.Sent.Objects[Probe.Sent.Count - 1].Get('data',''))) > 0);
    Assert(Pos('private.wav', DecodeStringBase64(Probe.Sent.Objects[Probe.Sent.Count - 1].Get('data',''))) = 0);
    Adapter.TickMedia;
    Assert(Probe.Sent.Objects[Probe.Sent.Count - 1].Get('type','') = 'song.preview.end');
    Relay('{"type":"player.assigned","playerId":"phone","slot":2}');
    Assert(Probe.Last.Get('slot', 0) = 2);
    Assert(Probe.Last.Get('name', '') = 'Daniel');
    Assert(Probe.Last.Get('difficulty', 0) = 2);
    Assert(Probe.Last.Get('avatarFile', '') = 'phone.jpg');
    Relay('{"type":"control.command","playerId":"phone","command":"game.pause","commandId":7}');
    Assert(Probe.Last.Get('slot', 0) = 2);
    Assert(Probe.Last.Get('role', '') = 'controller');
    Relay('{"type":"settings.update","playerId":"phone","settings":{"micDelayMs":20}}');
    Assert(Probe.Last.Get('slot', 0) = 2);
    Before := Probe.Received.Count;
    Relay('{"type":"game.state","state":"lobby","songSeq":0}');
    Assert(Probe.Received.Count = Before, 'Server roster cannot drive game screen');
    Before := Probe.Sent.Count;
    Relay('{"type":"song.state.request"}');
    Assert(TJSONObject(Probe.Sent.Items[Before]).Get('state', '') = 'player_setup');
    Assert(TJSONObject(Probe.Sent.Items[Before+1]).Get('type', '') = 'continuous.state');
    Assert(not TJSONObject(Probe.Sent.Items[Before+1]).Get('active', true));
    Inc(Before);
    Assert(TJSONObject(Probe.Sent.Items[Before+1]).Get('type', '') = 'api.state');
    Assert(TJSONObject(Probe.Sent.Items[Before+1]).Arrays['playlists'].Objects[0].Get('name', '') = 'Startup list');
    Assert(TJSONObject(Probe.Sent.Items[Before+1]).Find('library') = nil);
    Assert(Pos('private.wav', Probe.Sent.Items[Before+1].AsJSON) = 0);

    Game('{"type":"song.select.state","playlists":[{"index":0,"name":"Old list"}]}');
    Before := Probe.Sent.Count;
    Game('{"type":"playlist.library","playlists":[{"index":0,"name":"Updated list","fixedOrder":true,"items":[{"itemIndex":0,"songId":3}]}],"curPlaylist":-1}');
    Assert(Probe.Sent.Count = Before + 1, 'Metadata edits send only the API update');
    Assert(Adapter.Songs.Count = 1, 'Playlist edits preserve the song snapshot');
    Assert(TJSONObject(Probe.Sent.Items[Before]).Get('type', '') = 'api.state');
    Assert(TJSONObject(Probe.Sent.Items[Before]).Arrays['playlists'].Objects[0].Get('fixedOrder', false));
    Assert(TJSONObject(Probe.Sent.Items[Before]).Arrays['playlists'].Objects[0].Arrays['items'].Objects[0].Get('songId', -1) = 3);
    Relay('{"type":"control.command","playerId":"phone","commandId":41,"command":"song.list","args":{"offset":0,"limit":10}}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Objects['data'].Arrays['songs'].Objects[0].Get('title', '') = 'Startup song');

    Before := Probe.Sent.Count;
    Relay('{"type":"song.state.request"}');
    for I := Before to Probe.Sent.Count - 1 do
      if TJSONObject(Probe.Sent.Items[I]).Get('type', '') = 'song.select.state' then
        Assert(TJSONObject(Probe.Sent.Items[I]).Arrays['playlists'].Objects[0].Get('name', '') = 'Updated list',
          'Screen replay must not restore stale playlist metadata');

    Relay('{"type":"clock.sync.ping","playerId":"phone","clientSendUs":987654321.5}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('hostReceiveUs', int64(0)) = TestClock);
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('clientSendUs', double(0)) = 987654321.5);
    Game('{"type":"song.select.state","currentSong":{"audioPath":"private.wav","title":"Test"},"results":[{"txtPath":"private.txt"}],"library":[{"audioPath":"other.wav"}],"playlistItems":[{"songId":4,"title":"Playlist song","audioPath":"private.wav"}]}');
    Assert(Pos('private', Probe.Sent.Items[Probe.Sent.Count-1].AsJSON) = 0);
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Find('library') = nil);
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Arrays['playlistItems'].Count = 1,
      'Sanitized current playlist items must reach clients');
    Assert(Adapter.Songs.Count = 1, 'Game library must feed generic song snapshot');
    Assert(Adapter.Songs.Id <> '', 'Song snapshot needs a stable content identity');
    CatalogId := Adapter.Songs.Id;
    Game('{"type":"song.select.state","searchActive":true,"visibleSongs":1,"results":[{"songId":8}]}');
    Game('{"type":"song.select.state","searchActive":true,"visibleSongs":1,"results":[{"songId":9}]}');
    Assert(Adapter.Songs.Id = CatalogId, 'Local filters must not invalidate catalog pagination');
    Relay('{"type":"song.state.request"}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Arrays['results'].Objects[0].Get('songId', -1) = 9,
      'A second filter with the same count must replace the cached results');
    Game('{"type":"song.select.state","selectedSongId":8}');
    Relay('{"type":"song.state.request"}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Arrays['playlistItems'].Count = 1,
      'Partial selection updates must preserve full cached metadata for reconnect');

    Relay('{"type":"control.command","playerId":"phone","commandId":42,"command":"song.list","args":{"offset":0,"limit":10}}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('accepted', false));
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Objects['data'].Arrays['songs'].Count = 1);

    Game('{"type":"song.started","songSeq":1,"mediaStartUs":2000000}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('hostSongStartUs', int64(0)) = TestClock - 2000000);
    VerifyLyricLine(0, 'Ordinary first lyric', false);
    VerifyLyricLine(1, 'Selected concealed lyric', true);
    VerifyLyricLine(2, 'Ordinary lyric returns', false);
    Game('{"type":"song.position","songSeq":1,"mediaStartUs":3000000,"hostStateUs":120000000,"scoringSongTimeUs":2980000}');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('hostStateUs', int64(0)) = 120000000,
      'I/O processing must preserve the game-thread clock capture');
    Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('hostSongStartUs', int64(0)) = 117000000);
    Game('{"type":"song.ended","songSeq":1}');
    Before := Probe.Sent.Count;
    Relay('{"type":"song.state.request"}');
    for I := Before to Probe.Sent.Count - 1 do
    begin
      Assert(TJSONObject(Probe.Sent.Items[I]).Get('type', '') <> 'song.started', 'Ended audio must not restart');
      Assert(TJSONObject(Probe.Sent.Items[I]).Get('type', '') <> 'song.lyrics', 'Ended lyrics must not replay');
    end;
    Before := Probe.Received.Count;
    Relay('{"type":"remote.players.snapshot","players":[{"playerId":"phone","name":"Daniel","slot":2,"role":"controller"}]}');
    Assert(Probe.Received.Count = Before + 1, 'Snapshot should be delivered once');
    Relay('{"type":"player.left","playerId":"phone"}');
    Relay('{"type":"song.state.request"}');
    for I := 0 to Probe.Sent.Count - 1 do
      Assert(TJSONObject(Probe.Sent.Items[I]).Get('protocol', 0) = 1);
    {$IFDEF UNIX}CheckCoverCancellation;{$ENDIF}
    MediaPath := GetTempFileName;
    try
      FileStream := TFileStream.Create(MediaPath, fmCreate);
      Payload := 'abcdefghij';
      try FileStream.WriteBuffer(Payload[1], Length(Payload)); finally FileStream.Free; end;
      Snapshot := TJSONObject.Create(['type', 'song.library']);
      Snapshot.Add('library', TJSONArray.Create);
      Snapshot.Arrays['library'].Add(TJSONObject.Create(['songId', 7, 'audioPath', MediaPath]));
      try Assert(Adapter.FromGame(Snapshot)); finally Snapshot.Free; end;
      CheckLiveAudio;
      Relay('{"type":"song.preview.request","requestId":"media","creditEnabled":true,"songId":7,"purpose":"song-preview","rangeStart":2,"rangeEnd":5}');
      Adapter.TickMedia;
      Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('statusCode', 0) = 206);
      Before := Probe.Sent.Count;
      Relay('{"type":"song.preview.credit","requestId":"other","bytes":32768}');
      Relay('{"type":"song.preview.credit","requestId":"media","bytes":262145}');
      Adapter.TickMedia;
      Assert(Probe.Sent.Count = Before);
      Relay('{"type":"song.preview.credit","requestId":"media","bytes":4}');
      Adapter.TickMedia;
      Assert(DecodeStringBase64(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('data', '')) = 'cdef');
      Adapter.TickMedia;
      Assert(TJSONObject(Probe.Sent.Items[Probe.Sent.Count-1]).Get('type', '') = 'song.preview.end');
      Relay('{"type":"song.preview.request","requestId":"cancelled","songId":7,"purpose":"song-preview"}');
      Relay('{"type":"song.preview.cancel","requestId":"cancelled"}');
      Before := Probe.Sent.Count;
      Adapter.TickMedia;
      Assert(Probe.Sent.Count = Before, 'Cancelled media must not emit another message');
    finally DeleteFile(MediaPath); end;
    Game('{"type":"continuous.state","active":true}');
    Relay('{"type":"bridge.disconnected"}');
    Before := Probe.Sent.Count;
    Game('{"type":"game.state","state":"results","songSeq":1}');
    Assert(Probe.Sent.Count = Before);
    Relay('{"type":"room.resumed","roomId":"room","displayCode":"TEST","hostToken":"private"}');
    Assert(Probe.Sent.Count > Before);
    Assert(TJSONObject(Probe.Sent.Items[Before+1]).Get('type', '') = 'continuous.state');
    Assert(TJSONObject(Probe.Sent.Items[Before+1]).Get('active', false),
      'Reconnect must replay actual continuous activity before API readiness');
    Game('{"type":"continuous.state","active":false,"reason":"exhausted"}');
    Before := Probe.Sent.Count;
    Snapshot := nil;
    Relay('{"type":"song.state.request"}');
    Assert(not TJSONObject(Probe.Sent.Items[Before+1]).Get('active', true),
      'A stopped session must not replay an old active snapshot');
    Relay('{"type":"player.joined","playerId":"original","name":"Original singer","slot":2}');
    Game('{"type":"song.library","library":[{"songId":7,"catalogKey":"stable-file","title":"Fixture"}]}');
    Game('{"type":"continuous.state","active":true}');
    Game('{"type":"song.started","songSeq":31,"songId":7}');
    Relay('{"type":"bridge.disconnected"}');
    Relay('{"type":"player.left","playerId":"original"}');
    Relay('{"type":"player.joined","playerId":"replacement","name":"Other singer","slot":2}');
    Relay('{"type":"player.joined","playerId":"late","name":"Late singer","slot":3}');
    Game('{"type":"game.state","state":"singing","songSeq":31,"players":[{"playerId":"replacement","name":"Other singer","slot":2},{"playerId":"late","name":"Late singer","slot":3}]}');
    Relay('{"type":"player.left","playerId":"late"}');
    Game('{"type":"ack","commandId":99,"accepted":true}');
    Game('{"type":"p2p.ice","playerId":"original"}');
    Game('{"type":"score.snapshot","songSeq":31,"players":[{"slot":2,"scoreTotal":9000}]}');
    Game('{"type":"song.ended","songSeq":31,"players":[{"slot":2,"scoreTotal":9000},{"slot":3,"scoreTotal":4000}]}');
    Game('{"type":"continuous.state","active":false,"reason":"exhausted"}');
    Before := Probe.Sent.Count;
    Relay('{"type":"room.resumed","roomId":"room","displayCode":"TEST"}');
    for I := Before to Probe.Sent.Count - 1 do
      if TJSONObject(Probe.Sent.Items[I]).Get('type', '') = 'song.results' then
      begin
        Snapshot := TJSONObject(Probe.Sent.Items[I]);
        Assert(Snapshot.Arrays['rounds'].Count = 1);
        Assert(Snapshot.Arrays['rounds'].Objects[0].Get('catalogKey', '') = 'stable-file');
        Assert(Snapshot.Arrays['rounds'].Objects[0].Arrays['participants'].Objects[0].Get('playerId', '') = 'original',
          'Results retain the singer at song start, not the replacement in the slot');
          Assert(Snapshot.Arrays['rounds'].Objects[0].Arrays['participants'].Count = 2);
          Assert(Snapshot.Arrays['rounds'].Objects[0].Arrays['participants'].Objects[1].Get('playerId', '') = 'late',
            'Results retain newly admitted singers after they leave');
        Assert(Snapshot.Arrays['rounds'].Objects[0].Arrays['players'].Objects[0].Get('scoreTotal', 0) = 9000);
          Assert(Snapshot.Arrays['rounds'].Objects[0].Arrays['players'].Objects[1].Get('slot', 0) = 3);
          Assert(Snapshot.Arrays['rounds'].Objects[0].Arrays['players'].Objects[1].Get('scoreTotal', 0) = 4000);
      end;
    Assert(Assigned(Snapshot), 'Reconnect must contain the result journal');
    Game('{"type":"song.library","library":[{"songId":4},{"songId":9}],"playlistItems":[{"songId":4},{"songId":9}],"curPlaylist":-1}');
    Game('{"type":"song.select.state","playlists":[{"index":0,"name":"Edited","items":[{"songId":9}]}],"playlistItems":[{"songId":9,"audioPath":"private.wav"}],"curPlaylist":0}');
    Before := Probe.Sent.Count;
    Game('{"type":"input.state","inputs":[],"playerColors":["#123456","#ABCDEF"]}');
    Assert(TJSONObject(Probe.Sent.Items[Before]).Get('type', '') = 'api.state');
    Assert(Probe.Sent.Objects[Before].Get('curPlaylist', -1) = 0);
    Assert(Probe.Sent.Objects[Before].Arrays['playlists'].Objects[0].Get('name', '') = 'Edited');
    Assert(Probe.Sent.Objects[Before].Arrays['playlistItems'].Count = 1);
    Assert(Probe.Sent.Objects[Before].Arrays['playlistItems'].Objects[0].Get('songId', -1) = 9,
      'A color update must not restore a removed item from the last catalog snapshot');
    Assert(Pos('private', Probe.Sent.Objects[Before].AsJSON) = 0);
    Assert(TJSONObject(Probe.Sent.Items[Before]).Arrays['playerColors'].Strings[1] = '#ABCDEF');
    Before := Probe.Sent.Count;
    Game('{"type":"input.state","inputs":[],"playerColors":["#123456","#ABCDEF"]}');
    Assert(Probe.Sent.Count = Before + 1, 'Unchanged colors must not republish API metadata');
    Before := Probe.Sent.Count;
    Game('{"type":"song.library","library":[]}');
    Assert(TJSONObject(Probe.Sent.Items[Before]).Get('type', '') = 'api.state');
    Assert(TJSONObject(Probe.Sent.Items[Before]).Arrays['playerColors'].Strings[0] = '#123456',
      'Catalog refresh must retain the game color palette');
    Game('{"type":"continuous.handoff","songId":3}');
    Before := Probe.Sent.Count;
    Relay('{"type":"room.resumed","roomId":"room","displayCode":"TEST"}');
    Snapshot := nil;
    for I := Before to Probe.Sent.Count - 1 do
      if TJSONObject(Probe.Sent.Items[I]).Get('type', '') = 'continuous.handoff' then
        Snapshot := TJSONObject(Probe.Sent.Items[I]);
    Assert(Assigned(Snapshot), 'Pending handoff must be replayed after reconnect');
    Assert(Snapshot.Get('songId', -1) = 3);
    Game('{"type":"song.started","songId":3,"songSeq":50}');
    Before := Probe.Sent.Count;
    Relay('{"type":"room.resumed","roomId":"room","displayCode":"TEST"}');
    for I := Before to Probe.Sent.Count - 1 do
      Assert(TJSONObject(Probe.Sent.Items[I]).Get('type', '') <> 'continuous.handoff',
        'Started songs must not replay an obsolete confirmation request');
    Relay('{"type":"audio.pitch.debug","slot":2,"playerId":"replacement","enabled":true}');
    Assert(Probe.Last.Get('type', '') = 'audio.pitch.debug');
    Assert(Probe.Last.Get('enabled', false) and (Probe.Last.Get('playerId', '') = 'replacement'));
    Before := Probe.Sent.Count;
    Game('{"type":"audio.pitch.result","slot":2,"playerId":"replacement","hash":4294967295,"timed":true}');
    Assert(Probe.Sent.Count = Before + 1);
    Snapshot := Probe.Sent.Objects[Before];
    Assert((Snapshot.Get('type', '') = 'audio.pitch.result') and Snapshot.Get('timed', false));
    Assert(Snapshot.Get('hash', Int64(0)) = 4294967295);
    Assert(Snapshot.Get('playerId', '') = 'replacement');
    Before := Probe.Sent.Count;
    Relay('{"type":"room.resumed","roomId":"room","displayCode":"TEST"}');
    for I := Before to Probe.Sent.Count - 1 do
      Assert(Probe.Sent.Objects[I].Get('type', '') <> 'audio.pitch.result',
        'Private pitch comparisons must never be replayed');
    CheckLargeRoom;
  finally Adapter.Free; Probe.Free; end;
  WriteLn('Native relay protocol: profile/slot merge, controls, clocks, state authority, privacy and ended-song replay passed');
end.
