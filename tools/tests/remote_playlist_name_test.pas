program remote_playlist_name_test;
{$mode Delphi}{$H+}{$ASSERTIONS ON}
uses URemoteControl;
var Command: TRemoteControlCommand;
begin
 Assert(TryParseRemoteControlCommand('song.joker', Command));
 Assert(Command = rccSongJoker);
 Assert(RemoteControlCommandToString(Command) = 'song.joker');
 Assert(IsSongRemoteControlCommand(Command));
 Assert(TryParseRemoteControlCommand('playlist.toggleFixedOrder', Command));
 Assert(Command = rccPlaylistToggleFixedOrder);
 Assert(RemoteControlCommandToString(Command) = 'playlist.toggleFixedOrder');
 Assert(IsSongRemoteControlCommand(Command));
 Assert(IsValidRemotePlaylistName('Relay native test'));
 Assert(not IsValidRemotePlaylistName('Relay native test?'));
 Assert(not IsValidRemotePlaylistName('../outside'));
 Assert(not IsValidRemotePlaylistName('CON'));
 Assert(not IsValidRemotePlaylistName('COM1.txt'));
 Assert(not IsValidRemotePlaylistName('trailing.'));
 Assert(not IsValidRemotePlaylistName(''));
 WriteLn('Remote playlist filename validation passed');
end.
