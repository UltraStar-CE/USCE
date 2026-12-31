program TestRemoteGuest;
{$mode delphi}{$H+}
uses SysUtils, URemoteGuest;
procedure Check(Value: boolean);
begin
  if not Value then raise Exception.Create('Unexpected guest state');
end;
var Guest: TRemoteGuest;
begin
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
