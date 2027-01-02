program PlaylistMissingTest;
{$mode Delphi}{$codepage utf8}

uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, UPath, UPathUtils, USong, USongs, UPlaylist, ULog, URemoteSongLibrary,
  UIni, UCatCovers, fpjson, jsonparser;

var
  Snapshot: TJSONObject;
  Rows: TSongFilterRows;
  I: integer;
  Order: TPlaylistSortOrder;

procedure Check(OK: boolean; const Msg: string);
begin
  if not OK then raise Exception.Create(Msg);
end;

procedure AddSong(const Title: UTF8String);
var
  Song: TSong;
begin
  Song := TSong.Create;
  Song.Path := PlaylistPath;
  Song.Audio := Path('test.ogg');
  Song.Artist := 'Björk';
  Song.Title := Title;
  SetLength(CatSongs.Song, Length(CatSongs.Song) + 1);
  CatSongs.Song[High(CatSongs.Song)] := Song;
end;

begin
  Check(ParamCount = 1, 'Expected a temporary directory');
  SetMultiByteConversionCodePage(CP_UTF8);
  PlaylistPath := Path(UTF8String(ParamStr(1))).Append('playlist-test');
  Check(CreateDir(PlaylistPath.ToNative), 'Test directory must be new');
  Log := TLog.Create;
  CatSongs := TCatSongs.Create;
  PlaylistMan := TPlaylistManager.Create;
  try
    AddSong('One');
    AddSong('Two: reprise');
    PlaylistMan.AddPlaylist('Test');
    PlaylistMan.Playlists[0].FixedOrder := true;
    Check(PlaylistMan.AddItem(0, 0, false) and PlaylistMan.AddItem(1, 0, false), 'Seed playlist');

    CatSongs.Song[1].Free;
    SetLength(CatSongs.Song, 1);
    PlaylistMan.LoadPlayLists;
    AddSong('Three');
    Check(PlaylistMan.AddItem(1, 0, false), 'Append while Two is unavailable');
    PlaylistMan.LoadPlayLists;
    PlaylistMan.Mode := smPlaylist;
    PlaylistMan.CurPlayList := 0;
    Check(CatSongs.SetFilter('Test', fltPlaylist) = 2, 'Selection must skip unavailable entries');
    Check(Length(PlaylistMan.Playlists[0].Items) = 3, 'Missing song was dropped on save');
    Check(PlaylistMan.Playlists[0].Items[1].SongID = -1, 'Unresolved catalog index');

    Snapshot := TJSONObject(GetJSON('{"test":true' + RemotePlaylistFieldsJson + '}'));
    try
      Check(Snapshot.Arrays['playlists'].Objects[0].Integers['size'] = 2, 'Remote count');
      Check(Snapshot.Arrays['playlists'].Objects[0].Arrays['items'].Count = 2, 'Remote list');
      Check(Snapshot.Arrays['playlistItems'].Count = 2, 'Active list');
      Check(Snapshot.Arrays['playlistItems'].Objects[1].Integers['itemIndex'] = 1, 'Remote position');
      Check(Snapshot.Arrays['playlistItems'].Objects[1].Strings['title'] = 'Three', 'Remote title');
      Check(PlaylistMan.AvailableItemIndex(0, 1) = 2, 'Remote edit skips offline entry');
      Check(PlaylistMan.AvailableItemIndex(0, 2) = -1, 'Reject invalid remote edit');
    finally
      Snapshot.Free;
    end;
    Check(PlaylistMan.NextAvailableSong(0) = 1, 'Skip missing song');
    Check(PlaylistMan.NextAvailableSong(1) = 0, 'Wrap after last song');
    AddSong('Two: reprise');
    PlaylistMan.ReindexAllPlaylists;
    Check(PlaylistMan.Playlists[0].Items[1].SongID = 2, 'Live refresh restores missing song');
    PlaylistMan.LoadPlayLists;
    with PlaylistMan.Playlists[0] do
      Check(FixedOrder and (Length(Items) = 3) and (Items[0].SongID = 0) and
        (Items[1].SongID = 2) and (Items[2].SongID = 1), 'Order after restart');
    for I := 0 to High(CatSongs.Song) do CatSongs.Song[I].Free;
    SetLength(CatSongs.Song, 0);
    PlaylistMan.LoadPlayLists;
    Check(PlaylistMan.NextAvailableSong(0) = -1, 'No playable songs');
    Check(Length(CatSongs.PlaylistMask('', 0)) = 0, 'Empty playlist selection');
    PlaylistMan.SavePlayList(0);
    PlaylistMan.LoadPlayLists;
    Check(Length(PlaylistMan.Playlists[0].Items) = 3, 'Entire library offline');

    AddSong('Two: reprise');
    AddSong('Three');
    PlaylistMan.ReindexAllPlaylists;
    CatSongs.Song[0].Genre := 'Rock';
    CatSongs.Song[1].Genre := 'Jazz';
    CatSongs.Song[0].GenreASCII := 'rock';
    CatSongs.Song[1].GenreASCII := 'jazz';
    CatSongs.Song[0].Edition := 'A';
    CatSongs.Song[1].Edition := 'B';
    CatSongs.Song[0].Language := 'French';
    CatSongs.Song[1].Language := 'English';
    for Order in [psoEdition, psoGenre, psoLanguage] do
    begin
      PlaylistMan.SortPlaylist(Order, 0);
      PlaylistMan.LoadPlayLists;
      with PlaylistMan.Playlists[0] do
      begin
        Check((Length(Items) = 3) and (Items[2].Title = 'One') and
          (Items[2].SongID = -1), 'Sort keeps offline songs last');
        Check(Items[0].SongID = Ord(Order <> psoEdition), 'Sort compares available songs by field');
      end;
    end;
    SetLength(PlaylistMan.Playlists, 3);
    PlaylistMan.Playlists[0].Name := 'Rock, Pop';
    PlaylistMan.Playlists[1].Name := 'Rock';
    PlaylistMan.Playlists[2].Name := 'Jazz "Live"';
    SetLength(PlaylistMan.Playlists[1].Items, 1);
    SetLength(PlaylistMan.Playlists[2].Items, 1);
    PlaylistMan.Playlists[1].Items[0].SongID := 0;
    PlaylistMan.Playlists[2].Items[0].SongID := 1;
    Check(CatSongs.SetFilter('rock', fltPlaylist) = 2, 'partial name and offline song');
    Check(CatSongs.SetFilter('"Rock"', fltPlaylist) = 1, 'exact playlist excludes longer name');
    Check(CatSongs.SetFilter('"Rock, Pop"', fltPlaylist) = 2, 'literal separator');
    Check(CatSongs.SetFilter('"Rock", "Jazz ""Live""", ', fltPlaylist) = 2, 'playlist union');
    SetLength(Rows, 2);
    Rows[0].Kind := fltPlaylist;
    Rows[0].Query := 'rock; jazz';
    Rows[1].Kind := fltGenre;
    Rows[1].Query := 'Jazz';
    Check((CatSongs.SetFilters(Rows) = 1) and CatSongs.Song[1].Visible, 'playlist and genre');
    Check(CatSongs.SetFilter('missing', fltPlaylist) = 0, 'no playlist match');

    // Rebuild the same catalog as the song browser does after a settings change.
    Ini := TIni(TIni.NewInstance);
    CatCovers := TCatCovers(TCatCovers.NewInstance);
    Songs := TSongs(TSongs.NewInstance);
    Songs.SongList := TList.Create;
    try
      for I := 0 to High(CatSongs.Song) do
      begin
        CatSongs.Song[I].FolderPath := '/Test/';
        Songs.SongList.Add(CatSongs.Song[I]);
      end;
      PlaylistMan.Playlists[1].Items[0].Artist := CatSongs.Song[0].Artist;
      PlaylistMan.Playlists[1].Items[0].Title := CatSongs.Song[0].Title;
      Ini.Sorting := Ord(sTitle);
      CatSongs.Refresh;
      Check((CatSongs.SetFilter('"Rock"', fltPlaylist) = 1) and CatSongs.Song[1].Visible and
        (CatSongs.Song[1].Title = 'Two: reprise'), 'Playlist follows a title sort');
      Ini.FolderDisplay := 1;
      CatSongs.Refresh;
      Check((CatSongs.SetFilter('"Rock"', fltPlaylist) = 1) and CatSongs.Song[2].Visible and
        (CatSongs.Song[2].Title = 'Two: reprise'), 'Playlist follows inserted folder cards');
    finally
      FreeAndNil(Songs);
      FreeAndNil(CatCovers);
      FreeAndNil(Ini);
    end;
  finally
    FreeAndNil(PlaylistMan);
    for I := 0 to High(CatSongs.Song) do CatSongs.Song[I].Free;
    FreeAndNil(CatSongs);
    FreeAndNil(Log);
  end;
  WriteLn('PASS: offline playlist edits, Party selection, live refresh and restart');
end.
