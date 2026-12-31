program PlaylistDelimiterTest;
{$mode Delphi}{$codepage utf8}
uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UPath, UPathUtils, USong, USongs, UPlaylist, ULog;
var
  I: integer;
  Legacy: TextFile;

procedure AddSong(const Artist, Title: UTF8String);
var Song: TSong;
begin
  Song := TSong.Create;
  Song.Path := PlaylistPath;
  Song.Audio := Path('test.ogg');
  Song.Artist := Artist;
  Song.Title := Title;
  SetLength(CatSongs.Song, Length(CatSongs.Song) + 1);
  CatSongs.Song[High(CatSongs.Song)] := Song;
end;
begin
  SetMultiByteConversionCodePage(CP_UTF8);
  PlaylistPath := Path(UTF8String(ParamStr(1))).Append('punctuation');
  if not CreateDir(PlaylistPath.ToNative) then raise Exception.Create('Need new test directory');
  Log := TLog.Create;
  CatSongs := TCatSongs.Create;
  PlaylistMan := TPlaylistManager.Create;
  try
    AddSong('Björk', 'Two: reprise');
    AddSong('A:B', 'One');
    AddSong('#Band', 'Two');
    AddSong('Ж:Z', 'Encore : live');
    PlaylistMan.AddPlaylist('Test');
    for I := 0 to 3 do
      if not PlaylistMan.AddItem(I, 0, false) then raise Exception.Create('Seed playlist');
    PlaylistMan.LoadPlayLists;
    with PlaylistMan.Playlists[0] do
    begin
      if Length(Items) <> 4 then raise Exception.Create('Song count after reload');
      for I := 0 to High(Items) do
        if Items[I].SongID <> I then raise Exception.Create('Changed song identity');
    end;
    for I := 0 to High(CatSongs.Song) do CatSongs.Song[I].Free;
    SetLength(CatSongs.Song, 0);
    PlaylistMan.LoadPlayLists;
    PlaylistMan.SavePlayList(0);
    AddSong('Björk', 'Two: reprise');
    AddSong('A:B', 'One');
    AddSong('#Band', 'Two');
    AddSong('Ж:Z', 'Encore : live');
    PlaylistMan.LoadPlayLists;
    with PlaylistMan.Playlists[0] do
    begin
      if Length(Items) <> 4 then raise Exception.Create('Song count after offline save');
      for I := 0 to High(Items) do
        if Items[I].SongID <> I then raise Exception.Create('Changed song identity after offline save');
    end;
    AssignFile(Legacy, PlaylistPath.Append(PlaylistMan.Playlists[0].Filename).ToNative);
    Rewrite(Legacy);
    try
      WriteLn(Legacy, '#Name: Old : List');
      WriteLn(Legacy, '#FixedOrder: On');
      WriteLn(Legacy, '#Comment : before songs');
      WriteLn(Legacy, '#Songs:');
      WriteLn(Legacy, '#Comment: ignored');
      WriteLn(Legacy, 'Björk:Two: reprise');
      WriteLn(Legacy, 'Björk:Two : reprise');
    finally
      CloseFile(Legacy);
    end;
    PlaylistMan.LoadPlayLists;
    if PlaylistMan.Playlists[0].Items[1].SongID <> -1 then
      raise Exception.Create('Offline legacy song unexpectedly matched');
    PlaylistMan.SavePlayList(0);
    AddSong('Björk', 'Two : reprise');
    PlaylistMan.ReindexAllPlaylists;
    with PlaylistMan.Playlists[0].Items[1] do
      if (SongID <> 4) or (Artist <> 'Björk') or (Title <> 'Two : reprise') then
        raise Exception.Create('Compact legacy song not restored by library refresh');
    PlaylistMan.LoadPlayLists;
    with PlaylistMan.Playlists[0] do
      if (Name <> 'Old : List') or not FixedOrder or (Length(Items) <> 2) or
         (Items[0].SongID <> 0) or (Items[1].SongID <> 4) then raise Exception.Create('Legacy playlist');
  finally
    FreeAndNil(PlaylistMan);
    for I := 0 to High(CatSongs.Song) do CatSongs.Song[I].Free;
    FreeAndNil(CatSongs);
    FreeAndNil(Log);
  end;
  WriteLn('PASS: playlist punctuation, UTF-8 artists, headers and compact legacy entries');
end.
