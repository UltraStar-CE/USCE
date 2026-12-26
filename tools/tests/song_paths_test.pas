program SongPathsTest;
{$mode Delphi}
uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} SysUtils, UPath, UPathUtils;

procedure CheckRoot(Index: integer; const Expected: IPath);
begin
  if (Index >= SongPaths.Count) or
     not (SongPaths[Index] as IPath).Equals(Expected.GetAbsolutePath.AppendPathDelim) then
    raise Exception.Create('Missing root at ' + IntToStr(Index) + ': ' + Expected.ToNative);
end;

var
  Root, Child, Other: IPath;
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
  WriteLn('PASS: recursive song paths in both orders, duplicates, siblings and shared prefixes');
end.
