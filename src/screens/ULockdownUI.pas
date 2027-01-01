unit ULockdownUI;

{$mode delphi}

interface

uses UMenu, Classes;

function SelectPartyLibrary: boolean;
procedure RestorePartyLibrary;
procedure RebuildLibrary(ShowBrowser: boolean);

function ActivateLibraryLockdown(Selected: TList; const Password: UTF8String): boolean;
procedure ToggleLibraryLockdown;
function RequestLockdownAccess(Target: PMenu): boolean;

implementation

uses SysUtils, ULibraryLockdown, UGraphic, UDisplay, UIni, ULanguage,
  UScreenPopup, UScreenSongJumpto, USongs, UPlaylist, USong, UMain, UNote;

var
  PendingTarget: PMenu;
  PendingPassword: UTF8String;
  ConfirmingPassword: boolean;

procedure RebuildLibrary(ShowBrowser: boolean);
begin
  PlaylistMan.UnsetPlaylist;
  CurrentSong := nil;
  CatSongs.Refresh;
  ScreenSong.GenerateThumbnails;
  ScreenSong.Interaction := 0;
  ScreenSong.ChessboardMinLine := 0;
  ScreenSong.ListMinLine := 0;
  ScreenSong.ResetRandomSongState;
  if ShowBrowser then ScreenSong.OnShow;
  ScreenSongJumpto.ResetFilters;
  PublishSongLibrary;
end;

function ActivateLibraryLockdown(Selected: TList; const Password: UTF8String): boolean;
begin
  Result := LibraryLockdown.Activate(Songs.SongList, Selected, Password);
  if not Result then Exit;
  ScreenSongJumpto.Visible := false;
  ScreenSong.StopMusicPreview;
  RebuildLibrary(true);
end;

procedure PasswordAccessResult(Value: boolean; Data: Pointer);
var Password: UTF8String;
begin
  Password := ScreenPopupInsertUser.Password;
  ScreenPopupInsertUser.Password := '';
  if not Value then Exit;
  if not LibraryLockdown.CheckPassword(Password) then
  begin
    ScreenPopupError.ShowPopup(Language.Translate('LOCKDOWN_WRONG_PASSWORD'));
    Exit;
  end;
  // Authorize this one transition without releasing the library restriction.
  Display.Fade := 0;
  if PendingTarget = nil then
  begin
    if Ini.AskbeforeDel = 1 then
      Display.CurrentScreen^.CheckFadeTo(nil, 'MSG_QUIT_USDX')
    else
    begin
      Display.NextScreenWithCheck := nil;
      Display.CheckOK := true;
    end;
  end
  else Display.NextScreen := PendingTarget;
end;

function RequestLockdownAccess(Target: PMenu): boolean;
begin
  Result := not LibraryLockdown.Active;
  if Result then Exit;
  // Do not overwrite a pending password prompt with repeated close/key events.
  if ScreenPopupInsertUser.Visible then Exit;
  PendingTarget := Target;
  ScreenPopupInsertUser.ShowPasswordPrompt(
    Language.Translate('LOCKDOWN_PASSWORD'),
    Language.Translate('LOCKDOWN_ACCESS'), @PasswordAccessResult, nil);
end;

function BrowserSelection: TList;
var I: integer;
begin
  Result := TList.Create;
  for I := 0 to High(CatSongs.Song) do
    if not CatSongs.Song[I].Main and
       (CatSongs.Song[I].Visible or (CatSongs.CatNumShow = -1)) then
      Result.Add(CatSongs.Song[I]);
end;

function SelectPartyLibrary: boolean;
var Selected: TList;
begin
  Selected := BrowserSelection;
  try
    Result := PartySelection.Apply(Songs.SongList, Selected);
  finally
    Selected.Free;
  end;
end;

procedure RestorePartyLibrary;
begin
  if not PartySelection.Active then Exit;
  PartySelection.Restore(Songs.SongList);
  RebuildLibrary(false);
  Songs.ReplayDeferredReload;
end;

procedure TogglePasswordResult(Value: boolean; Data: Pointer);
var
  Password: UTF8String;
  Selected: TList;
begin
  Password := ScreenPopupInsertUser.Password;
  ScreenPopupInsertUser.Password := '';
  if ScreenSongJumpto.Visible then StartTextInput;
  if not Value then
  begin
    PendingPassword := '';
    ConfirmingPassword := false;
    Exit;
  end;
  if LibraryLockdown.Active then
  begin
    if not LibraryLockdown.Unlock(Songs.SongList, Password) then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('LOCKDOWN_WRONG_PASSWORD'));
      Exit;
    end;
    ScreenSongJumpto.Visible := false;
    ScreenSong.StopMusicPreview;
    RebuildLibrary(true);
    Songs.ReplayDeferredReload;
    Exit;
  end;
  if not ConfirmingPassword then
  begin
    if Password = '' then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('LOCKDOWN_PASSWORD_EMPTY'));
      Exit;
    end;
    PendingPassword := Password;
    ConfirmingPassword := true;
    ScreenPopupInsertUser.ShowPasswordPrompt(Language.Translate('LOCKDOWN_CONFIRM'),
      Language.Translate('LOCKDOWN_CONFIRM_HINT'), @TogglePasswordResult, nil);
    Exit;
  end;
  ConfirmingPassword := false;
  if Password <> PendingPassword then
  begin
    PendingPassword := '';
    ScreenPopupError.ShowPopup(Language.Translate('LOCKDOWN_MISMATCH'));
    Exit;
  end;
  PendingPassword := '';
  Selected := BrowserSelection;
  try
    if not ActivateLibraryLockdown(Selected, Password) then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('LOCKDOWN_NO_SONGS'));
      Exit;
    end;
  finally
    Selected.Free;
  end;
end;

procedure ToggleLibraryLockdown;
begin
  if Songs.Processing or PartySelection.Active then Exit;
  PendingPassword := '';
  ConfirmingPassword := false;
  if LibraryLockdown.Active then
    ScreenPopupInsertUser.ShowPasswordPrompt(Language.Translate('LOCKDOWN_UNLOCK'),
      Language.Translate('LOCKDOWN_UNLOCK_HINT'), @TogglePasswordResult, nil)
  else
    ScreenPopupInsertUser.ShowPasswordPrompt(Language.Translate('LOCKDOWN_PASSWORD'),
      Language.Translate('LOCKDOWN_START_HINT'), @TogglePasswordResult, nil);
end;

end.
