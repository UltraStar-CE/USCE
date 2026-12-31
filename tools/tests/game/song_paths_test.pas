program SongPathsTest;
{$mode Delphi}
uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} SysUtils, UPath, UPathUtils, USong;

procedure CheckFolder(Index: integer; const Dir: IPath; const Expected: UTF8String);
var
  Chart: IPath;
  Startup, Standalone: TSong;
begin
  Chart := Dir.Append('fixture.txt');
  Standalone := TSong.Create(Chart);
  try
    Startup := TSong.Create(Chart, SongFolderRoot(Index));
    try
      if (Startup.FolderPath <> Expected) or (Startup.Folder <> Standalone.Folder) or
         (Startup.FolderPath <> Standalone.FolderPath) then
        raise Exception.Create('Inconsistent library folder for ' + Chart.ToNative);
    finally
      Startup.Free;
    end;
  finally
    Standalone.Free;
  end;
end;

procedure CheckRoot(Index: integer; const Expected: IPath);
begin
  if (Index >= SongPaths.Count) or
     not (SongPaths[Index] as IPath).Equals(Expected.GetAbsolutePath.AppendPathDelim) then
    raise Exception.Create('Missing root at ' + IntToStr(Index) + ': ' + Expected.ToNative);
end;

var
  Root, Child, Other, Hidden, HiddenSongs: IPath;
begin
  Root := Path(UTF8String(ParamStr(1))).Append('Songs');
  Child := Root.Append('New');
  Other := Root.GetParent.Append('Songs2');
  AddSongPath(Root);
  AddSongPath(Child);
  AddSongPath(Root.AppendPathDelim, false);
  CheckRoot(0, Root);
  if SongPaths.Count <> 1 then raise Exception.Create('Redundant song roots');

  SongPaths.Clear;
  AddSongPath(Child, false);
  AddSongPath(Other);
  AddSongPath(Root.Append('Archive').Append('Old'));
  AddSongPath(Root, false);
  CheckRoot(0, Root);
  CheckRoot(1, Other);
  if SongPaths.Count <> 2 then raise Exception.Create('Nested roots left in list');

  Hidden := Root.Append('.usce');
  HiddenSongs := Hidden.Append('songs');
  if not HiddenSongs.CreateDirectory(true) then raise Exception.Create('Create hidden library');
  {$IFDEF MSWINDOWS}
  if FileSetAttr(Hidden.ToWide, faHidden) <> 0 then raise Exception.Create('Set hidden attribute');
  {$ENDIF}
  SongPaths.Clear;
  AddSongPath(Root, false);
  AddSongPath(HiddenSongs, false);
  CheckRoot(0, Root);
  CheckRoot(1, HiddenSongs);

  SongPaths.Clear;
  AddSongPath(Child, false);
  AddSongPath(HiddenSongs, false);
  AddSongPath(Root, false);
  CheckRoot(0, Root);
  CheckRoot(1, HiddenSongs);
  AddSongPath(Hidden, false);
  CheckRoot(1, Hidden);
  CheckFolder(1, HiddenSongs, '/.usce/songs/');
  if SongPaths.Count <> 2 then raise Exception.Create('Redundant roots inside hidden directory');

  SongPaths.Clear;
  AddSongPath(HiddenSongs, false);
  AddSongPath(Root, false);
  CheckRoot(0, HiddenSongs);
  CheckFolder(0, HiddenSongs, '/');
  CheckRoot(1, Root);
  WriteLn('PASS: recursive song paths, hidden roots, duplicates, siblings and shared prefixes');
end.
