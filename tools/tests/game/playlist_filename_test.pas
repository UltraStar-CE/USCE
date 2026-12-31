program PlaylistFilenameTest;
{$mode Delphi}{$codepage utf8}{$ASSERTIONS ON}
uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UPath, UPathUtils, UPlaylist;

var
  Lists: TPlaylistManager;
  Folder: string;
  Item: TPlaylist;
  FoundOriginal, FoundSlash, FoundLong, FoundCollision, FoundUTF8: boolean;
  LongName, Collision, LongUTF8, FirstFile, SecondFile, UTF8File: UTF8String;
  Index: integer;

procedure Add(const Name, ExpectedFile: UTF8String);
var
  Index: integer;
begin
  Index := Lists.AddPlaylist(Name);
  Assert(Lists.Playlists[Index].Filename.ToUTF8 = ExpectedFile, Name);
  Assert(PlaylistPath.Append(ExpectedFile).IsFile, ExpectedFile);
end;

begin
  SetMultiByteConversionCodePage(CP_UTF8);
  Assert(ParamCount = 1);
  Folder := IncludeTrailingPathDelimiter(ParamStr(1)) + 'playlist-names';
  if not CreateDir(Folder) then raise Exception.Create('Expected a new test directory');
  PlaylistPath := Path(UTF8String(Folder));
  Lists := TPlaylistManager.Create;
  try
    Add('rock', 'rock.upl');
    Add('80s/rock', '80s_rock.upl');
    Add('80s\rock', '80s_rock2.upl');
    Add('80s:rock', '80s_rock3.upl');
    Add('CON.txt', '_CON.txt.upl');
    Add('Grüße?', 'Grüße_.upl');
    LongName := StringOfChar('a', 277);
    Collision := LongName + ' second';
    Index := Lists.AddPlaylist(LongName);
    FirstFile := Lists.Playlists[Index].Filename.ToUTF8;
    Assert(PlaylistPath.Append(FirstFile).IsFile);
    Lists.Playlists[Index].FixedOrder := true;
    Lists.SavePlayList(Index);
    Index := Lists.AddPlaylist(Collision);
    SecondFile := Lists.Playlists[Index].Filename.ToUTF8;
    Assert((FirstFile <> SecondFile) and PlaylistPath.Append(SecondFile).IsFile);
    LongUTF8 := 'x';
    while Length(LongUTF8) < 280 do LongUTF8 := LongUTF8 + '音';
    Index := Lists.AddPlaylist(LongUTF8);
    UTF8File := Lists.Playlists[Index].Filename.ToUTF8;
    Assert(UTF8Encode(UTF8Decode(UTF8File)) = UTF8File);
    Assert(PlaylistPath.Append(UTF8File).IsFile);
    Lists.LoadPlayLists;
    Assert(Length(Lists.Playlists) = 9);
    for Item in Lists.Playlists do
    begin
      if Item.Filename.ToUTF8 = 'rock.upl' then FoundOriginal := Item.Name = 'rock';
      if Item.Filename.ToUTF8 = '80s_rock.upl' then FoundSlash := Item.Name = '80s/rock';
      if Item.Filename.ToUTF8 = FirstFile then FoundLong := (Item.Name = LongName) and Item.FixedOrder;
      if Item.Filename.ToUTF8 = SecondFile then FoundCollision := (Item.Name = Collision) and not Item.FixedOrder;
      if Item.Filename.ToUTF8 = UTF8File then FoundUTF8 := Item.Name = LongUTF8;
    end;
    Assert(FoundOriginal and FoundSlash);
    Assert(FoundLong and FoundCollision and FoundUTF8);
  finally
    Lists.Free;
  end;
  WriteLn('PASS: playlist names survive collisions and reload');
end.
