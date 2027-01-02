program TestRemoteGuest;
{$mode delphi}{$H+}
uses SysUtils, fpjson, jsonparser, URemoteGuest;

type
  TTestGuest = class(TRemoteGuest)
    Command, Snapshot: string;
    RequestId, Start, SongId: integer;
    function SendControl(const Packet: UTF8String): boolean; override;
    procedure Page(Offset, Total: integer; const Items: string);
  end;

function TTestGuest.SendControl(const Packet: UTF8String): boolean;
var Message: TJSONObject;
begin
  Message := TJSONObject(GetJSON(Packet));
  try
    Command := Message.Get('command', '');
    RequestId := Message.Get('commandId', -1);
    Start := Message.Objects['args'].Get('offset', -1);
    Snapshot := Message.Objects['args'].Get('snapshotId', '');
    SongId := Message.Objects['args'].Get('songId', -1);
    Result := true;
  finally Message.Free; end;
end;

procedure TTestGuest.Page(Offset, Total: integer; const Items: string);
begin
  Handle(Format('{"type":"ack","commandId":%d,"accepted":true,"data":' +
    '{"offset":%d,"total":%d,"songs":[%s]}}', [RequestId, Offset, Total, Items]));
end;

procedure Check(Value: boolean);
begin
  if not Value then raise Exception.Create('Unexpected guest state');
end;

procedure CheckPages;
const Hidden = '{"songId":0,"visible":false}';
      InvisiblePage = Hidden + ',' + Hidden + ',' + Hidden + ',' + Hidden + ',' + Hidden;
      MixedPage = Hidden + ',{"songId":1,"title":"First","visible":true},' +
        Hidden + ',' + Hidden + ',{"songId":4,"title":"Second"}';
var Guest: TTestGuest;
begin
  Guest := TTestGuest.Create;
  try
    Guest.Phase := gpConnecting;
    Guest.Handle('{"type":"client.joined","playerId":"me","role":"controller","gameState":{"state":"song_select"}}');
    Guest.Handle('{"type":"api.state","libraryHash":"a","apiCapabilities":["song.list","song.select","song.start"]}');
    Check((Guest.Command = 'song.list') and (Guest.Start = 0));
    Guest.Page(0, 5, InvisiblePage);
    Guest.Navigate('select');
    Check((Guest.Count = 0) and (Guest.Command = 'menu.select'));
    Guest.Handle('{"type":"api.state","libraryHash":"b","apiCapabilities":["song.list","song.select","song.start"]}');
    Guest.Handle('{"type":"song.select.state","results":[]}');
    Guest.Page(0, 5000, InvisiblePage);
    Guest.Navigate('down');
    Check(Guest.Command = 'menu.down');
    Guest.Handle('{"type":"song.select.state","results":[{"songId":1}]}');
    Check((Guest.Command = 'song.list') and (Guest.Start = 0));
    Guest.Page(0, 16, MixedPage);
    Check((Guest.Count = 2) and (Guest.Titles[0] = 'First') and (Guest.Titles[1] = 'Second'));
    Guest.Navigate('down');
    Guest.Navigate('down');
    Check(Guest.Start = 5);
    Guest.Page(5, 16, InvisiblePage);
    Check(Guest.Start = 10);
    Guest.Page(10, 16, InvisiblePage);
    Check(Guest.Start = 15);
    Guest.Page(15, 16, '{"songId":15,"title":"Last"}');
    Check((Guest.Count = 1) and (Guest.Titles[0] = 'Last'));
    Guest.Navigate('up');
    Check(Guest.Start = 10);
    Guest.Page(10, 16, InvisiblePage);
    Guest.Page(5, 16, InvisiblePage);
    Check(Guest.Start = 0);
    Guest.Page(0, 16, MixedPage);
    Guest.Navigate('select');
    Check((Guest.Command = 'song.select') and (Guest.SongId = 4));
    Guest.Handle(Format('{"type":"ack","commandId":%d,"accepted":true}', [Guest.RequestId]));
    Guest.Handle('{"type":"song.select.state","selectedSongId":4}');
    Guest.Navigate('select');
    Check(Guest.Command = 'song.start');
    Guest.Navigate('down');
    Check((Guest.Start = 5) and (Guest.Snapshot = 'b'));
    Guest.Handle(Format('{"type":"ack","commandId":%d,"accepted":false,"reason":"snapshot_changed"}',
      [Guest.RequestId]));
    Check((Guest.Start = 0) and (Guest.Snapshot = '') and (Guest.Count = 0));
    Guest.Page(0, 10, InvisiblePage);
    Check(Guest.Start = 5);
    Guest.Page(5, 10, MixedPage);
    Check((Guest.Count = 2) and (Guest.Selected = 0));
    Guest.Navigate('up');
    Guest.Page(0, 10, InvisiblePage);
    Check((Guest.Count = 2) and (Guest.Selected = 0));
  finally Guest.Free; end;
end;

procedure CheckReplay(const State, Clock: string; ExpectPaused: boolean);
var Guest: TRemoteGuest;
begin
  Guest := TRemoteGuest.Create;
  try
    Guest.Phase := gpConnecting;
    Guest.Handle('{"type":"client.joined","playerId":"me","gameState":{"state":"' + State + '","songSeq":3}}');
    Check(Guest.Paused = ExpectPaused);
    Guest.Handle('{"type":"' + Clock + '","songSeq":3}');
    Guest.Handle('{"type":"song.lyrics","songSeq":3,"tracks":[{"text":"Current"}]}');
    Guest.Handle('{"type":"score.snapshot","songSeq":3,"players":[{"slot":1,"scoreTotal":420}]}');
    Check((Guest.Paused = ExpectPaused) and (Guest.Lyrics = 'Current') and (Guest.Scores = 'P1  420'));
    Guest.Handle('{"type":"game.state","state":"singing","songSeq":4}');
    Guest.Handle('{"type":"song.lyrics","songSeq":3,"tracks":[{"text":"Late"}]}');
    Check(not Guest.Paused and (Guest.Lyrics = '') and (Guest.Scores = ''));
    Guest.Handle('{"type":"song.lyrics","songSeq":4,"tracks":[{"text":"Next"}]}');
    Check(Guest.Lyrics = 'Next');
  finally Guest.Free; end;
end;

var Guest: TRemoteGuest;
begin
  CheckPages;
  CheckReplay('paused', 'song.paused', true);
  CheckReplay('singing', 'song.resumed', false);
  CheckReplay('singing', 'song.position', false);
  Check(GuestURL('wss://usdx.at/ws/host') = 'wss://usdx.at/ws/client');
  Check(GuestURL('file:///ws/host') = '');
  Check(GuestURL('https://usdx.at/') = 'wss://usdx.at/ws/client');
  Guest := TRemoteGuest.Create;
  try
    Guest.Phase := gpConnecting;
    Guest.Handle('{"type":"client.joined","playerId":"me","controllerPlayerId":"other","gameState":{"state":"song_select"}}');
    Check((Guest.Phase = gpJoined) and not Guest.Controller and (Guest.Screen = 'song select'));
    Guest.Handle('{"type":"game.state","state":"sing","songSeq":3,"controllerPlayerId":"me"}');
    Check(Guest.Controller);
    Guest.Handle('{"type":"song.started","songSeq":3,"title":"Test"}');
    Guest.Handle('{"type":"song.lyrics","songSeq":3,"tracks":[{"text":"Hello"}]}');
    Guest.Handle('{"type":"song.lyrics","songSeq":2,"tracks":[{"text":"Late"}]}');
    Guest.Handle('{"type":"score.snapshot","songSeq":3,"players":[{"slot":1,"scoreTotal":420}]}');
    Check((Guest.Lyrics = 'Hello') and (Guest.Song = 'Test') and (Guest.Scores = 'P1  420'));
    Guest.Handle('{"type":"song.paused","songSeq":3}');
    Check(Guest.Paused);
    Guest.Handle('{"type":"song.ended","songSeq":3}');
    Check((Guest.Lyrics = '') and not Guest.Paused);
    Guest.Handle('{"type":"host.disconnected"}');
    Check((Guest.Phase = gpFailed) and Guest.Disconnected and not Guest.Controller and (Guest.Scores = ''));
    Guest.Phase := gpConnecting;
    Guest.Handle('{"type":"client.joined","playerId":"me","role":"controller","controllerPlayerId":"other"}');
    Check(Guest.Controller);
    Guest.Handle('{"type":"game.state","controllerPlayerId":"other"}');
    Check(Guest.Controller);
    Guest.Handle('{"type":"game.state","players":[{"playerId":"me","role":"spectator"}]}');
    Check(not Guest.Controller);
    Guest.Handle('{"type":"player.assigned","playerId":"other","role":"controller"}');
    Check(not Guest.Controller);
    Guest.Handle('{"type":"player.assigned","playerId":"me","role":"controller"}');
    Check(Guest.Controller);
    Guest.Phase := gpConnecting;
    Guest.Handle('{"type":"join.use_default"}');
    Check((Guest.Phase = gpFailed) and (Guest.ErrorKey = 'REMOTE_VIEW_UNAVAILABLE'));
  finally Guest.Free; end;
  Writeln('Remote guest state tests passed');
end.
