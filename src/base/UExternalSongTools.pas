unit UExternalSongTools;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses USong, UPath;

function IsEditorExecutable(const ProgramPath: IPath): boolean;

procedure OpenExternalSongEditor(Song: TSong);

implementation

uses SysUtils, {$IFDEF MSWINDOWS}ProcessUnicode{$ELSE}Process{$ENDIF},
  {$IFDEF UNIX}BaseUnix,{$ENDIF} UIni, ULanguage, UGraphic, ULibraryLockdown, ULog;

var
  PendingManagerFolder: UTF8String;

function IsEditorExecutable(const ProgramPath: IPath): boolean;
begin
  Result := ProgramPath.IsAbsolute and ProgramPath.IsFile;
  {$IFDEF UNIX}
  if Result then Result := fpAccess(PChar(ProgramPath.ToNative), X_OK) = 0;
  {$ENDIF}
end;

procedure Launch(const Executable: UTF8String; const Args: array of UTF8String);
var
  ProgramPath: IPath;
  Child: TProcess;
  Arg: UTF8String;
begin
  if LibraryLockdown.Active then Exit;
  try
    ProgramPath := Path(UTF8Decode(Executable));
    if not IsEditorExecutable(ProgramPath) then
      raise Exception.Create('Executable path is missing or invalid');

    Child := TProcess.Create(nil);
    try
      {$IFDEF MSWINDOWS}
      Child.Executable := ProgramPath.ToWide;
      Child.CurrentDirectory := ProgramPath.GetParent.ToWide;
      for Arg in Args do
        Child.Parameters.Add(UTF8Decode(Arg));
      {$ELSE}
      Child.Executable := ProgramPath.ToNative;
      Child.CurrentDirectory := ProgramPath.GetParent.ToNative;
      for Arg in Args do
        Child.Parameters.Add(Arg);
      {$ENDIF}
      Child.Execute;
    finally
      Child.Free;
    end;
  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'External song tools');
      ScreenPopupError.ShowPopup(Language.Translate('EXTERNAL_SONG_LAUNCH_ERROR'));
    end;
  end;
end;

procedure ConfirmManager(Proceed: boolean; Data: Pointer);
begin
  if Proceed and (Ini.ExternalSongEditor = 1) and (PendingManagerFolder <> '') then
    Launch(Ini.ExternalSongEditorPaths[1], [PendingManagerFolder]);
  PendingManagerFolder := '';
end;

function ManagerFolderArgument(const Folder: UTF8String): UTF8String;
begin
  // Avoid a trailing backslash before a closing quote, but keep drive roots
  // absolute. A bare drive name selects that drive's working directory.
  Result := ExcludeTrailingPathDelimiter(Folder);
  if (Result = '') or ((Length(Result) = 2) and (Result[2] = ':') and
    (Result = ExtractFileDrive(Folder))) then Result := Folder;
end;

procedure OpenExternalSongEditor(Song: TSong);
var
  Folder, SongFile: IPath;
begin
  if (Ini.ExternalSongEditor = 0) or LibraryLockdown.Active then Exit;
  Folder := Song.Path.GetAbsolutePath;
  SongFile := Folder.Append(Song.FileName);
  case Ini.ExternalSongEditor of
    1:
      begin
        // Keep only the path across the modal, as the library can reload.
        PendingManagerFolder := ManagerFolderArgument(Folder.ToUTF8);
        ScreenPopupCheck.ShowPopup('EXTERNAL_SONG_MANAGER_CONFIRM', @ConfirmManager, nil, false);
      end;
    2: Launch(Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor], ['preview', SongFile.ToUTF8]);
    3: Launch(Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor], [SongFile.ToUTF8]);
  end;
end;

end.
