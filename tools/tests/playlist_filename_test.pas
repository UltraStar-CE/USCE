program PlaylistFilenameTest;
{$mode Delphi}{$codepage utf8}{$ASSERTIONS ON}
uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UPath, UPathUtils, UPlaylist;

var
  Lists: TPlaylistManager;
  Folder: string;
  Item: TPlaylist;
  FoundOriginal, FoundSlash: boolean;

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
    Add('GrÃ¼ÃŸe?', 'GrÃ¼ÃŸe_.upl');
    Lists.LoadPlayLists;
    Assert(Length(Lists.Playlists) = 6);
    for Item in Lists.Playlists do
    begin
      if Item.Filename.ToUTF8 = 'rock.upl' then FoundOriginal := Item.Name = 'rock';
      if Item.Filename.ToUTF8 = '80s_rock.upl' then FoundSlash := Item.Name = '80s/rock';
    end;
    Assert(FoundOriginal and FoundSlash);
  finally
    Lists.Free;
  end;
  WriteLn('PASS: playlist names survive collisions and reload');
end.
