program PlaylistMissingTest;
{$mode Delphi}{$codepage utf8}

uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UPath, UPathUtils, USong, USongs, UPlaylist, ULog, URemoteSongLibrary, fpjson, jsonparser,
  UGraphic, UThemes, UScreenSong, UMenuText, UMenuStatic;

var
  Snapshot: TJSONObject;
  I: integer;
  Order: TPlaylistSortOrder;

procedure Check(OK: boolean; const Msg: string);
begin
  if not OK then raise Exception.Create(Msg);
end;

procedure CheckFixedOrderSearch;
var Revision: QWord;
begin
  Theme := TTheme(TTheme.NewInstance);
  ScreenSong := TScreenSong(TScreenSong.NewInstance);
  SetLength(ScreenSong.Text, 1);
  SetLength(ScreenSong.Statics, 1);
  ScreenSong.Text[0] := TText(TText.NewInstance);
  ScreenSong.Statics[0] := TStatic(TStatic.NewInstance);
  try
    Revision := CatSongs.CatalogRevision;
    Check(PlaylistMan.ApplyPlaylist(0), 'Apply fixed order');
    Check((CatSongs.CatalogRevision > Revision) and (CatSongs.Song[0].Title = 'Three'),
      'A real reorder must replace the remote catalog');
    Revision := CatSongs.CatalogRevision;
    CatSongs.Song[0].Visible := false;
    CatSongs.ResetVisibleIndexCache;
    Check(PlaylistMan.ApplyPlaylist(0), 'Restore playlist after search');
    Check(CatSongs.Song[0].Visible and (CatSongs.VisibleSongs = 2), 'All available items visible again');
    Check(CatSongs.CatalogRevision = Revision, 'Clearing a search must preserve catalog IDs');
  finally
    ScreenSong.Text[0].FreeInstance;
    ScreenSong.Statics[0].FreeInstance;
    ScreenSong.FreeInstance;
    ScreenSong := nil;
    Theme.FreeInstance;
    Theme := nil;
  end;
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
    Check(Length(PlaylistMan.PartySongIndices) = 2, 'Party must skip unavailable entries');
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
    Check(Length(PlaylistMan.PartySongIndices) = 0, 'Empty Party pool');
    PlaylistMan.SavePlayList(0);
    PlaylistMan.LoadPlayLists;
    Check(Length(PlaylistMan.Playlists[0].Items) = 3, 'Entire library offline');

    AddSong('Two: reprise');
    AddSong('Three');
    PlaylistMan.ReindexAllPlaylists;
    CatSongs.Song[0].Genre := 'Rock';
    CatSongs.Song[1].Genre := 'Jazz';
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
    CheckFixedOrderSearch;
  finally
    FreeAndNil(PlaylistMan);
    for I := 0 to High(CatSongs.Song) do CatSongs.Song[I].Free;
    FreeAndNil(CatSongs);
    FreeAndNil(Log);
  end;
  WriteLn('PASS: offline playlist edits, Party selection, live refresh and restart');
end.
