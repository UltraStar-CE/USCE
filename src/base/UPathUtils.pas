{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL$
 * $Id$
 *}

unit UPathUtils;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  SysUtils,
  Classes,
  UPath;

var
  // Absolute Paths
  SoundPath:        IPath;
  SongPaths:        IInterfaceList;
  LogPath:          IPath;
  ThemePaths:       IInterfaceList;
  ScreenshotsPath:  IPath;
  CoverPaths:       IInterfaceList;
  LanguagesPath:    IPath;
  FontPaths:        IInterfaceList;
  ResourcesPath:    IPath;
  PlaylistPath:     IPath;
  WebsitePaths:     IInterfaceList;
  WebScoresPath:    IPath;
  AvatarsPaths:     IInterfaceList;
  {$IFDEF UseProjectM}
  VisualsPaths:     IInterfaceList;
  {$ENDIF}

function FindPath(out PathResult: IPath; const RequestedPath: IPath; NeedsWritePermission: boolean): boolean;
function FindPaths(out PathList: IInterfaceList; const Prefixes: IInterfaceList; Suffix: string): boolean;

function SongScanReaches(const Root, Child: IPath): boolean;
procedure InitializePaths;
procedure AddSongPath(const Path: IPath; CreateMissing: boolean = true);
function SongFolderRoot(Index: integer): IPath;

implementation

uses
  StrUtils,
  UPlatform,
  UCommandLine,
  ULog;

// CollectDirectories uses FileFind('*', faDirectory), which skips hidden
// directories. Only entries below the explicit scan root must be visible.
function SongScanReaches(const Root, Child: IPath): boolean;
var
  Current: IPath;
begin
  Result := false;
  if not Child.IsChildOf(Root, false) then Exit;
  Current := Child;
  while Length(Current.ToUTF8) > Length(Root.ToUTF8) do
  begin
    {$IFDEF MSWINDOWS}
    if (FileGetAttr(Current.RemovePathDelim.ToWide) and (faHidden or faSysFile)) <> 0 then Exit;
    {$ELSE}
    if StartsStr('.', Current.RemovePathDelim.GetName.ToUTF8) then Exit;
    {$ENDIF}
    Current := Current.GetParent;
  end;
  Result := true;
end;

procedure AddSpecialPath(var PathList: IInterfaceList; const Path: IPath;
  CreateMissing: boolean; Recursive: boolean = false);
var
  Index, Other: integer;
  PathAbs, OldPathAbs: IPath;
begin
  if (PathList = nil) then
    PathList := TInterfaceList.Create;

  if Path.Equals(PATH_NONE) then
    Exit;

  if CreateMissing then
  begin
    if not Path.CreateDirectory(true) then
    begin
      Log.LogWarn('Path "'+ Path.ToNative +'" not available', 'UPathUtils.AddSpecialPath');
      Exit;
    end;
  end
  else if not Path.IsDirectory() then
  begin
    Log.LogWarn('Path "'+ Path.ToNative +'" not available', 'UPathUtils.AddSpecialPath');
    Exit;
  end;

  PathAbs := Path.GetAbsolutePath.AppendPathDelim;
  for Index := 0 to PathList.Count - 1 do
  begin
    OldPathAbs := PathList[Index] as IPath;
    if OldPathAbs.Equals(PathAbs) then
    begin
      Log.LogInfo('Path "'+ PathAbs.ToNative +'" is already added, ignoring duplicate', 'UPathUtils.AddSpecialPath');
      Exit;
    end;

    if Recursive then
    begin
      // One song root covers visible descendants. Keep the earliest slot
      // and remove other directories the same scan will now visit.
      if SongScanReaches(OldPathAbs, PathAbs) then Exit;
      if not SongScanReaches(PathAbs, OldPathAbs) then Continue;
      for Other := PathList.Count - 1 downto Index + 1 do
        if SongScanReaches(PathAbs, PathList[Other] as IPath) then
          PathList.Delete(Other);
    end
    else
    begin
      // Preserve the more specific path for non-recursive asset lookups.
      if OldPathAbs.IsChildOf(PathAbs, false) then Exit;
      if not PathAbs.IsChildOf(OldPathAbs, false) then Continue;
    end;
    PathList[Index] := PathAbs;
    Exit;
  end;

  PathList.Add(PathAbs);
  Log.LogInfo('Path "'+ PathAbs.ToNative +'" added', 'UPathUtils.AddSpecialPath');
end;

// Explicit hidden directories can overlap an earlier library. Discovery must
// enter each root, but folder names follow the first match as on refresh.
function SongFolderRoot(Index: integer): IPath;
var
  I: integer;
  Earlier: IPath;
begin
  Result := SongPaths[Index] as IPath;
  for I := 0 to Index - 1 do
  begin
    Earlier := SongPaths[I] as IPath;
    if Result.IsChildOf(Earlier, false) then Exit(Earlier);
  end;
end;

procedure AddSongPath(const Path: IPath; CreateMissing: boolean);
begin
  AddSpecialPath(SongPaths, Path, CreateMissing, true);
end;

procedure AddCoverPath(const Path: IPath);
begin
  AddSpecialPath(CoverPaths, Path, true);
end;

(**
 * Initialize a path variable
 * After setting paths, make sure that paths exist
 *)
function FindPath(
  out PathResult: IPath;
  const RequestedPath: IPath;
  NeedsWritePermission: boolean): boolean;
begin
  Result := false;

  (*if (RequestedPath.Equals(PATH_NONE)) then
    Exit;*)

  // Make sure the directory exists
  if (not RequestedPath.CreateDirectory(true)) then
  begin
    PathResult := PATH_NONE;
    Exit;
  end;

  PathResult := RequestedPath.AppendPathDelim();

  if (NeedsWritePermission) and RequestedPath.IsReadOnly() then
    Exit;

  Result := true;
end;

function FindPaths(out PathList: IInterfaceList; const Prefixes: IInterfaceList; Suffix: string): boolean;
var
  I: integer;
begin
  for I := 0 to Prefixes.Count - 1 do
    AddSpecialPath(PathList, IPath(Prefixes[I]).Append(Suffix), true);
end;

(**
 * Function sets all absolute paths e.g. song path and makes sure the directorys exist
 *)
procedure InitializePaths;
var
  SharedPath, UserPath: IPath;
  ModifiableAssetPaths: IInterfaceList;
  I: integer;
begin
  // Log directory (must be writable)
  if (not FindPath(LogPath, Platform.GetLogPath, true)) then
  begin
    Log.FileOutputEnabled := false;
    Log.LogWarn('Log directory "'+ Platform.GetLogPath.ToNative +'" not available', 'UPathUtils.InitializePaths');
  end;

  SharedPath := Platform.GetGameSharedPath;
  UserPath := Platform.GetGameUserPath;
  ModifiableAssetPaths := Platform.GetModifiableAssetPaths;

  FindPath(SoundPath,     SharedPath.Append('sounds'),    false);
  FindPaths(ThemePaths, ModifiableAssetPaths, 'themes');
  FindPath(LanguagesPath, SharedPath.Append('languages'), false);
  FindPaths(FontPaths, ModifiableAssetPaths, 'fonts');
  FindPath(ResourcesPath, SharedPath.Append('resources'), false);
  FindPaths(WebsitePaths, Platform.GetWebsitePaths, 'webs');
  FindPaths(AvatarsPaths, ModifiableAssetPaths, 'avatars');
  {$IFDEF UseProjectM}
  FindPaths(VisualsPaths, ModifiableAssetPaths, Path('visuals').Append('projectM').ToUTF8());
  {$ENDIF}

  // Playlists are not shared as we need one directory to write too
  FindPath(PlaylistPath, UserPath.Append('playlists'), true);

  // Screenshot directory (must be writable)
  if (not FindPath(ScreenshotsPath, UserPath.Append('screenshots'), true)) then
  begin
    Log.LogWarn('Screenshot directory "'+ UserPath.ToNative +'" not available', 'UPathUtils.InitializePaths');
  end;

  // Add song paths
  if Length(Params.SongFolders) > 0 then
  begin
    for I := 0 to High(Params.SongFolders) do
      AddSongPath(Params.SongFolders[I], false);
  end
  else
  begin
{$IF Defined(DARWIN)}
    AddSongPath(Platform.GetMusicPath);
    AddSongPath(UserPath.Append('songs'));
{$ELSE}
    AddSongPath(SharedPath.Append('songs'));
    AddSongPath(UserPath.Append('songs'));
  {$IFDEF LINUX}
    AddSongPath(Platform.GetMusicPath, false);
  {$ENDIF}
{$IFEND}
  end;

  // Add category cover paths
  AddCoverPath(SharedPath.Append('covers'));
  AddCoverPath(UserPath.Append('covers'));
end;

end.
