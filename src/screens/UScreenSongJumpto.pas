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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/screens/UScreenSongJumpto.pas $
 * $Id: UScreenSongJumpto.pas 2199 2010-03-14 20:56:20Z brunzelchen $
 *}

unit UScreenSongJumpto;

{$mode delphi}
{$I switches.inc}

interface

uses UPath, UFilterPresets, UMenu, USongs, USong, UThemes, UShortcutKeys, sdl2, SysUtils, Classes, UMenuButton, USyncerWeb;

const
  FILTER_SLOTS = 3;
  SEARCH_DEBOUNCE_MS = 200;

type
  TSuggestionCache = record
    Context: UTF8String;
    Values, Keys: TStringList;
  end;

  TFilterSuggestionMenu = class(TMenu)
  public
    function Row(Index: integer): TButton;
    function RowCount: integer;
  end;

  TScreenSongJumpto = class(TMenu)
  private
    fVisible, fPlaylistSearch, fLockShortcutPending: boolean;
    fFooter, fLockIcons: TMenu;
    fSuggestions: TFilterSuggestionMenu;
    fValues, fValueKeys: TStringList;
    fValueCache: array[TSongFilter] of TSuggestionCache;
    fMatches: array of integer;
    fSyncerFooter: TMenu;
    fSyncerIndex, fSyncerFirst: integer;
    fSyncerResults: TSyncerSongs;
    fLikesRequest: TSyncerClient;
    fLikedCharts: TStringList;
    fLikesRevision: cardinal;
    fLikesNextRefresh: QWord;
    fLikesCancelled: boolean;
    fSyncerRequest: TSyncerClient;
    fSyncerMode, fSyncerPinned, fSyncerDismissed: boolean;
    fSyncerCharts: TPathDynArray;
    fSyncerSong: TSyncerSong;
    fSyncerDownloadID: Int64;
    fSyncerMessage: UTF8String;
    fSyncerDownloadStarted, fSyncerLibraryDeadline: QWord;
    fSuggestionContext, fSuggestionQuery: UTF8String;
    fSuggestionFocus, fPending: boolean;
    fChangedTick: cardinal;
    fSuggestionIndex, fSuggestionFirst, fSuggestionRows: integer;
    fSuggestionX, fSuggestionY, fSuggestionW: single;
    fLastPlayed, fVisSongs, fFocus, fFirst, fPlaylist: integer;
    fRows: TSongFilterRows;
    fLyricQueries: array of UTF8String;
    fTypingRow: integer;
    fPresetNames: TFilterPresetNames;
    fPresetName: UTF8String;
    fFolderReturn: UTF8String;
    fPresetPage: integer;
    fSlotKinds: array[0..FILTER_SLOTS-1] of integer;
    fInputs, fCategories: array[0..FILTER_SLOTS-1] of integer;
    fActions: array[0..3] of integer;
    procedure ChooseSyncerSong;
    function LikesFilterActive: boolean;
    function SongMatchesSyncerLikes(Song: TSong): boolean;
    function CanSearchSyncer: boolean;
    procedure StartSyncerSearch;
    procedure UpdateSyncerSearch;
    procedure CloseSyncerSearch;
    procedure StartSyncerDownload;
    function GetTypingQuery: UTF8String;
    procedure OpenPresets;
    procedure SavePreset;
    procedure PromptPresetName;
    procedure ChoosePreset(Index: integer);
    procedure UpdateSuggestions;
    procedure DrawSuggestions;
    procedure AcceptSuggestion;
    function SuggestionPrefix: UTF8String;
    procedure SetVisible(Value: boolean);
    procedure SetTextFound(Count: cardinal; SelectedSong: TSong);
    procedure SelectSyncerChart(const Chart: IPath);
    function FilterSummary: UTF8String;
    procedure RefreshRows;
    procedure Changed;
    procedure AddRow;
    procedure RemoveRow(Index: integer);
    procedure ActivateAction(Action: integer);
    procedure MoveFocus(Direction: integer);
  public
    procedure UpdateLikesFilter;
    procedure SuspendLikesFilter;
    procedure UpdateFilter;
    procedure ToggleSyncer;
    function SyncerKey(Key: cardinal; Repeated: boolean): boolean;
    procedure SyncerClick(MouseButton, X, Y: integer);
    procedure DrawSyncerResults;
    function ShowingSyncer: boolean;
    function OfferSyncer: boolean;
    property SyncerMessage: UTF8String read fSyncerMessage;
    procedure RestoreSearchInput;
    procedure LeaveSongScreen;
    procedure FlushChanges;
    procedure LibraryChanged(PreviousCategory: integer);
    function ApplyFilter: cardinal;
    constructor Create; override;
    destructor Destroy; override;
    function ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
      PressedDown: boolean; Repeated: boolean = false): boolean; override;
    function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
    procedure OnShow; override;
    procedure ResetFilters;
    procedure SetSearchText(const Query: UTF8String);
    procedure SetFolderFilter(const Query: UTF8String);
    function LeaveFolder: boolean;
    procedure SetTypingQuery(const Query: UTF8String);
    function SearchSummary: UTF8String;
    function ActiveLyricQuery(const Folded: UTF8String): UTF8String;
    property TypingQuery: UTF8String read GetTypingQuery;
    function Draw: boolean; override;
    function WaitingForSyncerSong: boolean;
    procedure SyncerLibraryUpdated(Reloaded: TList);
    property Visible: boolean read fVisible write SetVisible;

  end;

implementation

uses UFilesystem, UJoystick, ULyricSearch, USongFeatures, UFolderFilter, Math, USongProblems, UCommon, UDisplay, UFiles, UMusic, UGraphic, ULibraryLockdown, ULockdownUI,
  UHelp, UIni, ULanguage, ULog, UMain, UParty, URenderer, UPlaylist,
  UScreenOptionsAdvanced, UScreenSong, UUnicodeUtils, UMenuInteract, UMenuText, UAge, UFilterTerms, Contnrs, sha1, UPlatform, UPathUtils, UScreenPopup;

const ID = 'ID_016';

function TFilterSuggestionMenu.Row(Index: integer): TButton;
begin
  Result := Button[Index];
end;

function TFilterSuggestionMenu.RowCount: integer;
begin
  Result := Length(Button);
end;

constructor TScreenSongJumpto.Create;
var S, I: integer; Category: TThemeSelectSlide; Input: TThemeButton;
begin
  inherited Create;
  fTypingRow := -1;
  AddText(Theme.SongJumpto.TextFound);
  LoadFromTheme(Theme.SongJumpto);
  for S := 0 to FILTER_SLOTS - 1 do
  begin
    Category := Theme.SongJumpto.SelectSlideType;
    Inc(Category.Y, S * Theme.SongJumpto.RowSpacing);
    fCategories[S] := AddSelectSlide(Category, fSlotKinds[S], Theme.SongJumpto.IType);
    Input := Theme.SongJumpto.ButtonSearchText;
    Inc(Input.Y, S * Theme.SongJumpto.RowSpacing);
    fInputs[S] := AddButton(Input);
    Button[fInputs[S]].Text[0].Writable := true;
  end;
  for I := 0 to 3 do
    fActions[I] := AddButton(Theme.SongJumpto.FilterActions[I]);
  fSuggestions := TFilterSuggestionMenu.Create;
  if Length(Theme.SongJumpto.Statics) > 0 then
    fSuggestions.AddStatic(Theme.SongJumpto.SuggestionPanel);
  fFooter := TMenu.Create;
  fFooter.LoadFromTheme(Theme.SongJumpto.Footer);
  if Theme.SongJumpto.CustomLockIcons then
  begin
    fLockIcons := TMenu.Create;
    fLockIcons.AddStatic(Theme.SongJumpto.LockedIcon);
    fLockIcons.AddStatic(Theme.SongJumpto.UnlockedIcon);
  end;
  SetLength(fRows, 1);
  fPlaylist := -1;
end;

destructor TScreenSongJumpto.Destroy;
var Kind: TSongFilter;
begin
  for Kind := Low(TSongFilter) to High(TSongFilter) do
  begin fValueCache[Kind].Values.Free; fValueCache[Kind].Keys.Free; end;
  if Assigned(fSyncerRequest) then fSyncerRequest.Terminate;
  fLikesRequest.Free;
  fLikedCharts.Free;
  fSyncerRequest.Free;
  fSyncerFooter.Free;
  fSuggestions.Free;
  fLockIcons.Free;
  fFooter.Free;
  inherited;
end;

// The likes filter has a value even though it has no text field.
function HasFilterValue(const Row: TSongFilterRow): boolean;
begin
  if Row.Kind = fltSyncerLikes then Exit(TSyncerClient.Enabled);
  Result := Trim(Row.Query) <> '';
end;

function TScreenSongJumpto.GetTypingQuery: UTF8String;
begin
  Result := '';
  if ((CatSongs.CatNumShow = -2) or fPending) and (fTypingRow >= 0) and (fTypingRow < Length(fRows)) then
    Result := fRows[fTypingRow].Query;
end;

function TScreenSongJumpto.SearchSummary: UTF8String;
begin
  Result := FilterSummary;
end;

procedure TScreenSongJumpto.SetTypingQuery(const Query: UTF8String);
var I: integer;
begin
  if Query = TypingQuery then Exit;
  if (CatSongs.CatNumShow <> -2) and not (fPending and (fTypingRow >= 0)) then
  begin
    ResetFilters;
    fPlaylistSearch := (CatSongs.CatNumShow = -3) and (PlaylistMan.CurPlayList <> -1);
    fPlaylist := PlaylistMan.CurPlayList;
  end;
  if fTypingRow < 0 then
  begin
    if Query = '' then Exit;
    fTypingRow := High(fRows);
    if (fTypingRow < 0) or HasFilterValue(fRows[fTypingRow]) then
    begin
      fTypingRow := Length(fRows);
      SetLength(fRows, fTypingRow + 1);
    end;
    fRows[fTypingRow].Kind := fltAll;
  end;
  CloseSyncerSearch;
  fSyncerDismissed := false;
  if Query = '' then fSyncerPinned := false;
  fRows[fTypingRow].Query := Query;
  if Query = '' then
  begin
    for I := fTypingRow to High(fRows)-1 do fRows[I] := fRows[I+1];
    SetLength(fRows, Length(fRows)-1);
    if Length(fRows) = 0 then
    begin
      SetLength(fRows, 1);
      fRows[0].Kind := fltAll;
    end;
    fTypingRow := -1;
  end;
  fLastPlayed := ScreenSong.Interaction;
  fPending := true;
  fChangedTick := SDL_GetTicks;
end;

function TScreenSongJumpto.LikesFilterActive: boolean;
var Row: integer;
begin
  if not TSyncerClient.Enabled then Exit(false);
  for Row := 0 to High(fRows) do
    if fRows[Row].Kind = fltSyncerLikes then Exit(true);
  Result := false;
end;

function TScreenSongJumpto.SongMatchesSyncerLikes(Song: TSong): boolean;
begin
  Result := Assigned(fLikedCharts) and (TSyncerClient.LikesForSong(fLikedCharts, Song) > 0);
end;

procedure TScreenSongJumpto.SuspendLikesFilter;
begin
  if Assigned(fLikesRequest) then
  begin
    fLikesCancelled := true;
    fLikesRequest.Terminate;
  end;
end;

procedure TScreenSongJumpto.UpdateLikesFilter;
var Active, ChangedMatches: boolean;
begin
  // Closing a filter or switching to a playlist may leave the old rows in
  // memory. Ignore late replies unless that search is still in use.
  Active := (fVisible or fPending or (CatSongs.CatNumShow = -2)) and
    LikesFilterActive and (Display.CurrentScreen = @ScreenSong) and (Display.NextScreen = nil);
  if not Active then SuspendLikesFilter
  // Keep the selection stable until the action using it has finished.
  else if (Display.NextScreenWithCheck <> nil) or ScreenSong.MakeMedley or
    ScreenSongMenu.Visible or ModalPopupOpen then Exit;
  if Assigned(fLikesRequest) and fLikesRequest.Finished then
  begin
    fLikesRequest.WaitFor;
    if Active and not fLikesCancelled and fLikesRequest.Succeeded then
    begin
      ChangedMatches := not Assigned(fLikedCharts) or not fLikedCharts.Equals(fLikesRequest.Likes);
      if ChangedMatches then
      begin
        if not Assigned(fLikedCharts) then
        begin
          fLikedCharts := TStringList.Create;
          fLikedCharts.CaseSensitive := true;
          fLikedCharts.Sorted := true;
        end;
        fLikedCharts.Assign(fLikesRequest.Likes);
        Inc(fLikesRevision);
        fPending := true;
        fSuggestionContext := #1;
        FlushChanges;
      end;
    end;
    FreeAndNil(fLikesRequest);
    fLikesNextRefresh := GetTickCount64 + 5000;
  end;
  if Active and not Assigned(fLikesRequest) and (GetTickCount64 >= fLikesNextRefresh) and
    TSyncerClient.Enabled then
  begin
    fLikesCancelled := false;
    fLikesRequest := TSyncerClient.BeginLikes;
  end;
end;

function TScreenSongJumpto.CanSearchSyncer: boolean;
begin
  Result := false;
  if LikesFilterActive or not TSyncerClient.Enabled or (ScreenSong.Mode <> smNormal) or
     ScreenSong.MakeMedley or ScreenSong.CoverFull or ScreenSongMenu.Visible or
     fPlaylistSearch or (CatSongs.CatNumShow = -3) or
     not (fVisible or fPending or (CatSongs.CatNumShow = -2)) then Exit;
  Result := SyncerSupportsFilters(fRows);
end;

function TScreenSongJumpto.OfferSyncer: boolean;
begin
  Result := not fSyncerMode and CanSearchSyncer;
end;

procedure TScreenSongJumpto.RestoreSearchInput;
begin
  if not fVisible then Exit;
  SetTextInput(true);
  Help.SetHelpID(ID);
end;

procedure TScreenSongJumpto.LeaveSongScreen;
begin
  if fSyncerMode or fSyncerPinned then Visible := false;
end;

procedure TScreenSongJumpto.ToggleSyncer;
begin
  FlushChanges;
  if ShowingSyncer or fSyncerPinned then
  begin
    CloseSyncerSearch;
    fSyncerPinned := false;
    fSyncerDismissed := true;
    Exit;
  end;
  if not CanSearchSyncer then Exit;
  if (fTypingRow < 0) and not fVisible then Visible := true;
  fSyncerPinned := true;
  fSyncerDismissed := false;
  if fVisible and (fFocus >= Length(fRows)) then fFocus := High(fRows);
  StartSyncerSearch;
end;

function TScreenSongJumpto.ShowingSyncer: boolean;
begin
  // A failed automatic lookup must not interrupt typing or cover local controls.
  Result := (fSyncerPinned and CanSearchSyncer) or (Length(fSyncerResults) > 0);
end;

procedure TScreenSongJumpto.StartSyncerSearch;
begin
  FlushChanges;
  if not CanSearchSyncer or Assigned(fSyncerRequest) then Exit;
  fSyncerRequest := TSyncerClient.Create(soSearch, fRows);
  fSyncerMode := true;
  fSyncerMessage := Language.Translate('SYNCER_SEARCHING');
  fSyncerIndex := 0;
  fSyncerFirst := 0;
  fSuggestionFocus := false;
end;

procedure TScreenSongJumpto.CloseSyncerSearch;
begin
  if not fSyncerMode then Exit;
  fSyncerMode := false;
  fSyncerDownloadID := 0;
  fSyncerLibraryDeadline := 0;
  fSyncerResults := nil;
  fSyncerMessage := '';
  fSyncerCharts := nil;
  if Assigned(fSyncerRequest) then fSyncerRequest.Terminate;
  fSuggestionFocus := false;
  fSuggestionContext := #1;
end;

procedure SyncerDownloadConfirmed(Value: boolean; Data: Pointer);
begin
  if Value then ScreenSongJumpto.StartSyncerDownload;
end;

procedure TScreenSongJumpto.ChooseSyncerSong;
begin
  if (fSyncerDownloadID <> 0) or (fSyncerIndex >= Length(fSyncerResults)) then Exit;
  fSyncerSong := fSyncerResults[fSyncerIndex];
  ScreenPopupCheck.ShowPopup(Format(Language.Translate('SYNCER_CONFIRM_DOWNLOAD'),
    [fSyncerSong.Artist, fSyncerSong.Title]), @SyncerDownloadConfirmed, nil);
end;

procedure TScreenSongJumpto.StartSyncerDownload;
begin
  if not fSyncerMode or (fSyncerDownloadID <> 0) or Assigned(fSyncerRequest) or
    not TSyncerClient.Enabled or (fSyncerSong.ID = 0) then Exit;
  fSyncerDownloadID := fSyncerSong.ID;
  fSyncerDownloadStarted := GetTickCount64;
  fSyncerRequest := TSyncerClient.Create(soDownload, nil, fSyncerDownloadID);
  fSyncerMessage := Language.Translate('SYNCER_DOWNLOADING');
end;

function TScreenSongJumpto.WaitingForSyncerSong: boolean;
begin
  Result := (fSyncerDownloadID > 0) and TSyncerClient.Enabled;
end;

procedure TScreenSongJumpto.SyncerLibraryUpdated(Reloaded: TList);
var I, N: integer; Song: TSong;
begin
  if not WaitingForSyncerSong then Exit;
  // The next refresh may retire these objects. Hand only paths to the worker.
  N := Length(fSyncerCharts);
  SetLength(fSyncerCharts, N + Reloaded.Count);
  for I := 0 to Reloaded.Count - 1 do
  begin
    Song := TSong(Reloaded[I]);
    fSyncerCharts[N + I] := Song.Path.Append(Song.FileName);
  end;
end;

procedure TScreenSongJumpto.SelectSyncerChart(const Chart: IPath);
var I, J: integer; Song: TSong; Folder, Name: IPath;
begin
  Folder := Chart.GetPath;
  Name := Chart.GetName;
  for J := 0 to High(CatSongs.Song) do
  begin
    Song := CatSongs.Song[J];
    if Song.Main or not Song.FileName.Equals(Name, not FileSystem.IsCaseSensitive) or
       not Song.Path.AppendPathDelim.Equals(Folder.AppendPathDelim, not FileSystem.IsCaseSensitive) then Continue;
    if not Song.Visible then
    begin
      ResetFilters;
      if Ini.FolderDisplay > 0 then SetFolderFilter(Song.FolderPath)
      else SetSearchText('');
      FlushChanges;
      if not Song.Visible then SetSearchText(Song.Title);
      FlushChanges;
    end;
    // Applying a folder filter can rebuild and reorder the category list.
    for I := 0 to High(CatSongs.Song) do
      if (CatSongs.Song[I] = Song) and Song.Visible then
      begin
        ScreenSong.SkipTo(CatSongs.VisibleIndex(I), I, CatSongs.VisibleSongs);
        ScreenSong.FixSelected;
        ScreenSong.SetScrollRefresh;
        Visible := false;
        Exit;
      end;
    Exit;
  end;
end;

procedure TScreenSongJumpto.UpdateSyncerSearch;
var Request: TSyncerClient; I: integer; Song: TSong; Existing: TList; Key: UTF8String;
begin
  if ModalPopupOpen then
  begin
    if fSyncerLibraryDeadline <> 0 then fSyncerLibraryDeadline := GetTickCount64 + 30000;
    Exit;
  end;
  if fSyncerMode and Assigned(fSyncerRequest) and (fSyncerRequest.Operation = soDownload) and
     (GetTickCount64 - fSyncerDownloadStarted >= 30000) then
    fSyncerMessage := Language.Translate('SYNCER_LONG_DOWNLOAD');
  if Assigned(fSyncerRequest) and fSyncerRequest.Finished then
  begin
    Request := fSyncerRequest;
    fSyncerRequest := nil;
    Request.WaitFor;
    try
      // A newer query can be waiting while the cancelled request winds down.
      if fSyncerMode then
      begin
        if Request.Operation = soLocate then
        begin
          if Request.Succeeded then SelectSyncerChart(Request.Chart);
        end
        else if not Request.Succeeded then
        begin
          fSyncerDownloadID := 0;
          fSyncerCharts := nil;
          if Request.PortRequired then fSyncerMessage := Language.Translate('SYNCER_PORT_REQUIRED')
          else if Request.ResponseCode = 403 then fSyncerMessage := Language.Translate('SYNCER_DOWNLOAD_DISABLED')
          else if Request.Operation = soSearch then
            fSyncerMessage := Language.Translate('SYNCER_CONNECTION_FAILED')
          else if Request.StatusUnknown then fSyncerMessage := Language.Translate('SYNCER_STILL_PENDING')
          else fSyncerMessage := Language.Translate('SYNCER_REQUEST_FAILED');
        end
        else if Request.Operation = soSearch then
        begin
          fSyncerResults := Request.Songs;
          if Length(fSyncerResults) = 0 then fSyncerMessage := Language.Translate('SYNCER_NO_MATCHES')
          else fSyncerMessage := '';
        end
        else
        begin
          fSyncerLibraryDeadline := GetTickCount64 + 30000;
          fSyncerMessage := Language.Translate('SYNCER_WAITING_FOR_LIBRARY');
          ScreenOptionsAdvanced.OfferSyncerFolder(sfDownload);
          // Already synchronized songs do not necessarily trigger a file event.
          Key := SyncerChartNameKey(fSyncerSong.Artist, fSyncerSong.Title);
          Existing := TList.Create;
          try
            for I := 0 to High(CatSongs.Song) do
            begin
              Song := CatSongs.Song[I];
              if not Song.Main and (SyncerChartNameKey(Song.Artist, Song.Title) = Key) then
                Existing.Add(Song);
            end;
            SyncerLibraryUpdated(Existing);
          finally
            Existing.Free;
          end;
        end;
      end;
    finally
      Request.Free;
    end;
  end;
  if WaitingForSyncerSong and (fSyncerLibraryDeadline <> 0) and not Assigned(fSyncerRequest) then
  begin
    if Length(fSyncerCharts) > 0 then
    begin
      fSyncerRequest := TSyncerClient.Create(soLocate, nil, fSyncerDownloadID, fSyncerCharts);
      fSyncerCharts := nil;
    end
    else if GetTickCount64 >= fSyncerLibraryDeadline then
    begin
      fSyncerLibraryDeadline := 0;
      fSyncerDownloadID := 0;
      fSyncerMessage := Language.Translate('SYNCER_CHECK_FOLDER');
    end;
  end;
end;

function TScreenSongJumpto.FilterSummary: UTF8String;
var R: integer;
begin
  Result := '';
  for R := 0 to High(fRows) do
    if HasFilterValue(fRows[R]) then
    begin
      if Result <> '' then Result := Result + ' / ';
      Result := Result + Theme.SongJumpto.IType[Ord(fRows[R].Kind)];
      if fRows[R].Kind <> fltSyncerLikes then Result := Result + ': ' + fRows[R].Query;
    end;
end;

procedure TScreenSongJumpto.RefreshRows;
var S, R, I, Delta: integer; OffsetY: real;
begin
  for I := 0 to High(Statics) do Statics[I].Texture.Y := Theme.SongJumpto.Statics[I].Y;
  for I := 0 to High(Theme.SongJumpto.Text) do Text[I + 1].Y := Theme.SongJumpto.Text[I].Y;
  Text[0].Y := Theme.SongJumpto.TextFound.Y;
  for I := 0 to 3 do Button[fActions[I]].Y := Theme.SongJumpto.FilterActions[I].Y;
  for S := 0 to FILTER_SLOTS - 1 do
  begin
    SelectsS[fCategories[S]].Y := Theme.SongJumpto.SelectSlideType.Y + S * Theme.SongJumpto.RowSpacing;
    Button[fInputs[S]].Y := Theme.SongJumpto.ButtonSearchText.Y + S * Theme.SongJumpto.RowSpacing;
  end;
  if fFocus < Length(fRows) then
  begin
    if fFocus < fFirst then fFirst := fFocus;
    if fFocus >= fFirst + FILTER_SLOTS then fFirst := fFocus - FILTER_SLOTS + 1;
  end;
  fFirst := EnsureRange(fFirst, 0, Max(0, Length(fRows) - FILTER_SLOTS));
  for S := 0 to FILTER_SLOTS - 1 do
  begin
    R := fFirst + S;
    Button[fInputs[S]].Visible := R < Length(fRows);
    SelectsS[fCategories[S]].Visible := R < Length(fRows);
    if R >= Length(fRows) then Continue;
    Button[fInputs[S]].Visible := fRows[R].Kind <> fltSyncerLikes;
    fSlotKinds[S] := Ord(fRows[R].Kind);
    UpdateSelectSlideOptions(fCategories[S], Theme.SongJumpto.IType, fSlotKinds[S]);
    Button[fInputs[S]].Text[0].Text := fRows[R].Query;
    Button[fInputs[S]].Selected := (fFocus = R);
    SelectsS[fCategories[S]].Selected := (fFocus = R);
  end;
  Button[fActions[0]].Visible := true;
  Button[fActions[0]].Text[0].Text := '';
  Button[fActions[1]].Text[0].Text := 'x';
  Button[fActions[2]].Visible := false;
  Button[fActions[3]].Text[0].Text := '';
  for I := 0 to 3 do Button[fActions[I]].Selected := fFocus = Length(fRows) + I;
  if Theme.SongJumpto.AutoHeightStatic > 0 then
  begin
    Delta := (FILTER_SLOTS - Min(FILTER_SLOTS, Length(fRows))) * Theme.SongJumpto.RowSpacing;
    Text[0].Y := Theme.SongJumpto.TextFound.Y - Delta;
    for I := 0 to 3 do
      if (I = 0) and (Theme.SongJumpto.FilterActions[0].Y >=
        Theme.SongJumpto.SelectSlideType.Y + FILTER_SLOTS * Theme.SongJumpto.RowSpacing) then
        Button[fActions[I]].Y := Theme.SongJumpto.FilterActions[I].Y - Delta;
    I := Theme.SongJumpto.AutoHeightStatic - 1;
    if (I <= High(Statics)) and (I <= High(Theme.SongJumpto.Statics)) then
      Statics[I].Texture.H := Theme.SongJumpto.Statics[I].H - Delta;
  end;
  if Length(fFooter.Text) >= 6 then
    if LibraryLockdown.Active then fFooter.Text[5].Text := Language.Translate('FILTER_UNLOCK')
    else fFooter.Text[5].Text := Language.Translate('FILTER_LOCK');
  if Theme.SongJumpto.CenterVertical and (Length(Statics) > 0) then
  begin
    OffsetY := (RenderH - Statics[0].Texture.H) / 2 - Statics[0].Texture.Y;
    for I := 0 to High(Statics) do Statics[I].Texture.Y := Statics[I].Texture.Y + OffsetY;
    for I := 0 to High(Text) do Text[I].Y := Text[I].Y + OffsetY;
    for I := 0 to High(Button) do Button[I].Y := Button[I].Y + OffsetY;
    for I := 0 to High(SelectsS) do SelectsS[I].Y := SelectsS[I].Y + OffsetY;
  end;
end;

procedure TScreenSongJumpto.Changed;
begin
  CloseSyncerSearch;
  fSyncerDismissed := false;
  fPending := true;
  fChangedTick := SDL_GetTicks;
  fSuggestionFocus := false;
  RefreshRows;
end;

procedure TScreenSongJumpto.UpdateFilter;
begin
  if fPending and (SDL_GetTicks - fChangedTick >= SEARCH_DEBOUNCE_MS) then FlushChanges;
  if fSyncerPinned and not CanSearchSyncer then fSyncerPinned := false;
  if fSyncerMode and (not CanSearchSyncer or (not fVisible and (fTypingRow < 0)) or
     (not fSyncerPinned and (fVisSongs > 0) and (fSyncerDownloadID = 0))) then
    CloseSyncerSearch;
  if Assigned(fSyncerRequest) or WaitingForSyncerSong then UpdateSyncerSearch;
  if not fPending and not fSyncerMode and not fSyncerDismissed and not Assigned(fSyncerRequest) and
     (fSyncerPinned or (fVisSongs = 0)) and (fVisible or (fTypingRow >= 0)) and
     (SDL_GetTicks - fChangedTick >= 500) and CanSearchSyncer then StartSyncerSearch;
end;

procedure TScreenSongJumpto.FlushChanges;
var SelectedSong: TSong;
begin
  if not fPending then Exit;
  fPending := false;
  SelectedSong := nil;
  if (ScreenSong.Interaction >= 0) and (ScreenSong.Interaction < Length(CatSongs.Song)) then
    SelectedSong := CatSongs.Song[ScreenSong.Interaction];
  SetTextFound(ApplyFilter, SelectedSong);
  ScreenSong.NextRandomSearchIdx := CatSongs.VisibleSongs;
end;

procedure TScreenSongJumpto.AddRow;
begin
  // Reuse an empty trailing row rather than adding a series of empty rows.
  if HasFilterValue(fRows[High(fRows)]) then SetLength(fRows, Length(fRows) + 1);
  fFocus := High(fRows);
  RefreshRows;
end;

procedure TScreenSongJumpto.RemoveRow(Index: integer);
var R: integer;
begin
  if Length(fRows) = 1 then
  begin
    if fRows[0].Kind = fltSyncerLikes then fRows[0].Kind := fltAll;
    fRows[0].Query := '';
  end
  else
  begin
    for R := Index to High(fRows) - 1 do fRows[R] := fRows[R + 1];
    SetLength(fRows, Length(fRows) - 1);
  end;
  fFocus := Min(Index, High(fRows));
  Changed;
end;

function PresetStore: TFilterPresets;
var Filename, Legacy: IPath;
begin
  ForceDirectories(PlaylistPath.ToNative);
  Filename := PlaylistPath.Append('filter-presets.json');
  Legacy := Platform.GetGameUserPath.Append('filter-presets.json');
  if not Filename.Exists and Legacy.Exists then
    if not Legacy.Rename(Filename) then
      raise Exception.Create(Language.Translate('FILTER_PRESET_MOVE_ERROR'));
  Result := TFilterPresets.Create(Filename);
end;

procedure PresetSaved(Value: boolean; Data: Pointer);
begin
  if Value then ScreenSongJumpto.SavePreset;
  if ScreenSongJumpto.Visible then StartTextInput;
end;

procedure PresetNamed(Value: boolean; Data: Pointer);
var Store: TFilterPresets;
begin
  if ScreenSongJumpto.Visible then StartTextInput;
  if not Value then Exit;
  ScreenSongJumpto.fPresetName := Trim(ScreenPopupInsertUser.Username);
  if ScreenSongJumpto.fPresetName = '' then Exit;
  try
    Store := PresetStore;
    try
      if Store.Contains(ScreenSongJumpto.fPresetName) then
        ScreenPopupCheck.ShowPopup(Format(Language.Translate('FILTER_PRESET_REPLACE'),
          [ScreenSongJumpto.fPresetName]), @PresetSaved, nil)
      else ScreenSongJumpto.SavePreset;
    finally Store.Free; end;
  except on E: Exception do ScreenPopupError.ShowPopup(E.Message); end;
end;

procedure PresetChosen(Value: integer; Data: Pointer);
begin
  if ScreenSongJumpto.Visible then StartTextInput;
  if Value >= 0 then ScreenSongJumpto.ChoosePreset(Value);
end;

procedure TScreenSongJumpto.OpenPresets;
var Store: TFilterPresets; Labels: array of UTF8String; Title: UTF8String;
begin
  FlushChanges;
  try
    Store := PresetStore;
    try fPresetNames := Store.Names; finally Store.Free; end;
    fPresetPage := EnsureRange(fPresetPage, 0, Max(0, Length(fPresetNames)-1));
    SetLength(Labels, 1);
    Labels[0] := Language.Translate('FILTER_PRESET_SAVE');
    Title := Language.Translate('FILTER_PRESET_TITLE');
    // The shared popup has three buttons: save, one preset, and next.
    if Length(fPresetNames) > 0 then
    begin
      SetLength(Labels, 2);
      Labels[1] := Format(Language.Translate('FILTER_PRESET_LOAD'), [fPresetNames[fPresetPage]]);
      Title := Format('%s (%d/%d)', [Title, fPresetPage+1, Length(fPresetNames)]);
    end;
    if Length(fPresetNames) > 1 then
    begin
      SetLength(Labels, 3);
      Labels[2] := Language.Translate('FILTER_PRESET_NEXT');
    end;
    if Length(fPresetNames) = 0 then
      ScreenPopupInfo.ShowPopup(Language.Translate('FILTER_PRESET_EMPTY'), Labels,
        @PresetChosen, nil, 0, -1, Title)
    else
      ScreenPopupInfo.ShowPopup('', Labels, @PresetChosen, nil, 0, -1, Title);
  except on E: Exception do ScreenPopupError.ShowPopup(E.Message); end;
end;

// Preserve the saved preset, dropping unavailable rows only in this session.
procedure RemoveSyncerLikes(var Rows: TSongFilterRows);
var I, N: integer;
begin
  N := 0;
  for I := 0 to High(Rows) do
    if Rows[I].Kind <> fltSyncerLikes then
    begin
      if I <> N then Rows[N] := Rows[I];
      Inc(N);
    end;
  SetLength(Rows, N);
  if N = 0 then
  begin
    SetLength(Rows, 1);
    Rows[0].Kind := fltAll;
  end;
end;

procedure TScreenSongJumpto.ChoosePreset(Index: integer);
var Store: TFilterPresets;
begin
  if Index = 0 then begin PromptPresetName; Exit; end;
  if (Index = 2) and (Length(fPresetNames) > 1) then
  begin
    fPresetPage := (fPresetPage+1) mod Length(fPresetNames);
    OpenPresets;
    Exit;
  end;
  if (Index <> 1) or (Length(fPresetNames) = 0) then Exit;
  try
    Store := PresetStore;
    try fRows := Store.Load(fPresetNames[fPresetPage]); finally Store.Free; end;
    if not TSyncerClient.Enabled then RemoveSyncerLikes(fRows);
    fFocus := 0; fFirst := 0;
    Changed;
    FlushChanges;
  except on E: Exception do ScreenPopupError.ShowPopup(E.Message); end;
end;

procedure TScreenSongJumpto.PromptPresetName;
begin
  ScreenPopupInsertUser.ShowTextPrompt(Language.Translate('FILTER_PRESET_SAVE'),
    'FILTER_PRESET_NAME_HINT', Language.Translate('FILTER_PRESET_SAVE'), @PresetNamed, nil);
end;

procedure TScreenSongJumpto.SavePreset;
var Store: TFilterPresets;
begin
  try
    Store := PresetStore;
    try Store.Save(fPresetName, fRows); finally Store.Free; end;
  except on E: Exception do ScreenPopupError.ShowPopup(E.Message); end;
end;

procedure TScreenSongJumpto.ActivateAction(Action: integer);
begin
  case Action of
    0: begin fPresetPage := 0; OpenPresets; end;
    1: begin SetLength(fRows, 1); fRows[0].Query := ''; fRows[0].Kind := fltAll;
         fFocus := 0; fFirst := 0; Changed; end;
    2: ToggleSyncer;
    3: begin FlushChanges; ToggleLibraryLockdown; fSuggestionContext := #1; end;
  end;
end;

procedure TScreenSongJumpto.MoveFocus(Direction: integer);
begin
  fFocus := (fFocus + Direction + Length(fRows) + 4) mod (Length(fRows) + 4);
  if (fFocus = Length(fRows) + 2) and not CanSearchSyncer then Inc(fFocus, Direction);
  RefreshRows;
end;

function TScreenSongJumpto.SyncerKey(Key: cardinal; Repeated: boolean): boolean;
begin
  Result := true;
  if (Key = SDLK_F6) and (ShortcutModState and (KMOD_CTRL or KMOD_ALT or KMOD_SHIFT) = 0) then
  begin
    if not Repeated then ToggleSyncer;
    Exit;
  end;
  if not ShowingSyncer then Exit(false);
  if (Key <> SDLK_ESCAPE) and (Length(fSyncerResults) = 0) then
    Exit((Key = SDLK_RETURN) or (Key = SDLK_UP) or (Key = SDLK_DOWN));
  if (fSyncerDownloadID <> 0) and ((Key = SDLK_UP) or (Key = SDLK_DOWN) or
     (Key = SDLK_HOME) or (Key = SDLK_END)) then Exit;
  case Key of
    SDLK_ESCAPE: if not Repeated then ToggleSyncer;
    SDLK_HOME: fSyncerIndex := 0;
    SDLK_END: fSyncerIndex := High(fSyncerResults);
    SDLK_UP: fSyncerIndex := Max(0, fSyncerIndex - 1);
    SDLK_DOWN: fSyncerIndex := Min(Max(0, High(fSyncerResults)), fSyncerIndex + 1);
    SDLK_RETURN: if not Repeated then ChooseSyncerSong;
    else Result := false;
  end;
end;

function TScreenSongJumpto.ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean = false): boolean;
var S: integer;
begin
  Result := true;
  if not PressedDown then Exit;
  if SyncerKey(PressedKey, Repeated) then Exit;
  if ShowingSyncer and ((PressedKey = SDLK_TAB) or (PressedKey = SDLK_AC_SEARCH) or
     (ShortcutModState and (KMOD_CTRL or KMOD_ALT) <> 0) or
     (PressedKey = SDLK_LEFT) or (PressedKey = SDLK_RIGHT) or (PressedKey = SDLK_INSERT)) then
    ToggleSyncer;
  if (ControllerKeyInput and (PressedKey = SDLK_AC_SEARCH)) or
     ((PressedKey = SDLK_SPACE) and (ShortcutModState and KMOD_CTRL <> 0)) then
  begin
    FlushChanges;
    UpdateSuggestions;
    fSuggestionFocus := Length(fMatches) > 0;
    Exit;
  end;
  if fSuggestionFocus then
    case PressedKey of
      SDLK_UP: begin fSuggestionIndex := Max(0, fSuggestionIndex - 1); Exit; end;
      SDLK_DOWN: begin fSuggestionIndex := Min(High(fMatches), fSuggestionIndex + 1); Exit; end;
      SDLK_RETURN: begin AcceptSuggestion; Exit; end;
      SDLK_ESCAPE: begin
    fSuggestionFocus := false;
    fSuggestionContext := #1;
    SetLength(fMatches, 0);
    Exit;
  end;
    end;
  if ShortcutModState and KMOD_ALT <> 0 then
  begin
    case PressedKey of
      SDLK_c: begin ActivateAction(1); Exit; end;
      SDLK_l: begin fLockShortcutPending := true; Exit; end;
    end;
    Exit;
  end;
  if (fFocus < Length(fRows)) and (fRows[fFocus].Kind <> fltSyncerLikes) and (IsAlphaNumericChar(CharCode) or
    IsPunctuationChar(CharCode) or (CharCode = 32)) then
  begin
    fRows[fFocus].Query := fRows[fFocus].Query + UCS4ToUTF8String(CharCode);
    Changed;
    Exit;
  end;
  case PressedKey of
    SDLK_F1: ScreenPopupHelp.ShowPopup;
    SDLK_TAB:
      if ShortcutModState and KMOD_SHIFT <> 0 then MoveFocus(-1) else MoveFocus(1);
    SDLK_ESCAPE: begin Visible := false; AudioPlayback.PlaySound(SoundLib.Back); end;
    SDLK_RETURN: if fFocus < Length(fRows) then Visible := false
                 else ActivateAction(fFocus - Length(fRows));
    SDLK_SPACE: if fFocus >= Length(fRows) then ActivateAction(fFocus - Length(fRows));
    SDLK_BACKSPACE:
      if fFocus < Length(fRows) then
      begin
        if (fRows[fFocus].Query = '') or (fRows[fFocus].Kind = fltSyncerLikes) then RemoveRow(fFocus)
        else
        begin
          S := fFocus - fFirst;
          Button[fInputs[S]].Text[0].DeleteLastLetter;
          fRows[fFocus].Query := Button[fInputs[S]].Text[0].Text;
          Changed;
        end;
      end;
    SDLK_DOWN:
      if not Repeated then
      begin
        if (fFocus = High(fRows)) and HasFilterValue(fRows[fFocus]) then AddRow
        else MoveFocus(1);
      end;
    SDLK_UP: MoveFocus(-1);
    SDLK_INSERT: AddRow;
    SDLK_LEFT, SDLK_RIGHT:
      if fFocus < Length(fRows) then
      begin
        S := Ord(fRows[fFocus].Kind);
        repeat
          if PressedKey = SDLK_LEFT then S := (S + Ord(High(TSongFilter))) mod (Ord(High(TSongFilter)) + 1)
          else S := (S + 1) mod (Ord(High(TSongFilter)) + 1);
        until not (((S = Ord(fltFolder)) and (Ini.FolderFiltering = 0)) or
          ((S = Ord(fltSyncerLikes)) and not TSyncerClient.Enabled));
        fRows[fFocus].Kind := TSongFilter(S);
        if TSongFilter(S) = fltSyncerLikes then fRows[fFocus].Query := '';
        Changed;
        FlushChanges;
      end
      else if PressedKey = SDLK_LEFT then MoveFocus(-1) else MoveFocus(1);
  end;
end;

const
  SyncerPageSize = 6;
  SyncerLeft = 0.05;
  SyncerTop = 0.17;
  SyncerRowHeight = 0.115;

procedure TScreenSongJumpto.SyncerClick(MouseButton, X, Y: integer);
var Row: integer;
begin
  if (MouseButton = SDL_BUTTON_RIGHT) or ((MouseButton = SDL_BUTTON_LEFT) and
     (Y >= RenderH * 0.9) and (X < RenderW * 0.3)) then
  begin ToggleSyncer; Exit; end;
  if (fSyncerDownloadID <> 0) or (Length(fSyncerResults) = 0) then Exit;
  case MouseButton of
    SDL_BUTTON_WHEELUP: SyncerKey(SDLK_UP, false);
    SDL_BUTTON_WHEELDOWN: SyncerKey(SDLK_DOWN, false);
    SDL_BUTTON_LEFT:
      begin
        Row := Floor((Y / RenderH - SyncerTop) / SyncerRowHeight);
        if (Row < 0) or (Row >= SyncerPageSize) or (X < RenderW * SyncerLeft) or
           (X >= RenderW * (1 - SyncerLeft)) or (Row + fSyncerFirst > High(fSyncerResults)) then Exit;
        fSyncerIndex := Row + fSyncerFirst;
        ChooseSyncerSong;
      end;
  end;
end;

function TScreenSongJumpto.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var S, R, I: integer; LX, LY: real; Area: TMouseOverRect;
  function Inside(B: integer): boolean;
  begin
    Result := Button[B].Visible and (LX >= Button[B].X) and (LX <= Button[B].X + Button[B].W) and
      (LY >= Button[B].Y) and (LY <= Button[B].Y + Button[B].H);
  end;
begin
  Result := true;
  if not BtnDown then Exit;
  if (Length(fMatches) > 0) and (X >= fSuggestionX) and
    (X <= fSuggestionX + fSuggestionW) and (Y >= fSuggestionY) and
    (Y < fSuggestionY + fSuggestionRows * Theme.SongJumpto.SuggestionRowHeight) then
  begin
    if (MouseButton = SDL_BUTTON_WHEELUP) or (MouseButton = SDL_BUTTON_WHEELDOWN) then fSuggestionFocus := false;
    if MouseButton = SDL_BUTTON_WHEELUP then fSuggestionFirst := Max(0, fSuggestionFirst - 1)
    else if MouseButton = SDL_BUTTON_WHEELDOWN then
      fSuggestionFirst := Min(Max(0, Length(fMatches) - fSuggestionRows), fSuggestionFirst + 1)
    else if MouseButton = SDL_BUTTON_LEFT then
    begin
      fSuggestionIndex := fSuggestionFirst + Trunc((Y - fSuggestionY) / Theme.SongJumpto.SuggestionRowHeight);
      AcceptSuggestion;
    end;
    Exit;
  end;
  if RightMbESC and (MouseButton = SDL_BUTTON_RIGHT) then begin Visible := false; Exit; end;
  if (MouseButton = SDL_BUTTON_WHEELUP) or (MouseButton = SDL_BUTTON_WHEELDOWN) then
  begin
    if MouseButton = SDL_BUTTON_WHEELUP then fFirst := Max(0, fFirst - 1)
    else fFirst := Min(Max(0, Length(fRows) - FILTER_SLOTS), fFirst + 1);
    fFocus := EnsureRange(fFocus, fFirst, Min(High(fRows), fFirst + FILTER_SLOTS - 1));
    RefreshRows; Exit;
  end;
  if MouseButton <> SDL_BUTTON_LEFT then Exit;
  // UScreenSong already converts mouse input to theme coordinates.
  LX := X;
  LY := Y;
  if CanSearchSyncer then
  begin
    Area := Text[0].GetMouseOverArea;
    if (LX >= Area.X) and (LX <= Area.X + Area.W) and
       (LY >= Area.Y) and (LY <= Area.Y + Area.H) then
    begin ToggleSyncer; Exit; end;
  end;
  for S := 0 to FILTER_SLOTS - 1 do
  begin
    R := fFirst + S;
    if R >= Length(fRows) then Break;
    if Inside(fInputs[S]) then begin fFocus := R; RefreshRows; Exit; end;
    Area := SelectsS[fCategories[S]].GetMouseOverArea;
    if (LX >= Area.X) and (LX <= Area.X + Area.W) and
       (LY >= Area.Y) and (LY < Area.Y + Area.H) then
      begin
        fFocus := R;
        if LX < Area.X + Area.W / 2 then ParseInput(SDLK_LEFT, 0, true)
        else ParseInput(SDLK_RIGHT, 0, true);
        Exit;
      end;
  end;
  for I := 0 to 3 do
    if Inside(fActions[I]) then begin fFocus := Length(fRows) + I; ActivateAction(I); Exit; end;
end;

procedure TScreenSongJumpto.LibraryChanged(PreviousCategory: integer);
var Kind: TSongFilter; HadPending: boolean;
begin
  HadPending := fPending;
  for Kind := Low(TSongFilter) to High(TSongFilter) do
  begin FreeAndNil(fValueCache[Kind].Values); FreeAndNil(fValueCache[Kind].Keys); end;
  fValues := nil;
  fValueKeys := nil;
  fPending := false;
  fSuggestionFocus := false;
  SetLength(fMatches, 0);
  fSuggestionContext := #1;
  if HadPending or (PreviousCategory = -2) or ((PreviousCategory = -3) and fPlaylistSearch) then
    fVisSongs := ApplyFilter;
end;

function TScreenSongJumpto.ActiveLyricQuery(const Folded: UTF8String): UTF8String;
var I: integer;
begin
  for I := High(fLyricQueries) downto 0 do
    if Pos(fLyricQueries[I], Folded) > 0 then Exit(fLyricQueries[I]);
  Result := '';
end;

function TScreenSongJumpto.ApplyFilter: cardinal;
var I: integer; Active, LikesActive: boolean;

  procedure AddQuery(Index: integer);
  var Q: UTF8String;
  begin
    Q := LyricQuery(fRows[Index].Query, fRows[Index].Kind = fltLyrics);
    if Q = '' then Exit;
    SetLength(fLyricQueries, Length(fLyricQueries) + 1);
    fLyricQueries[High(fLyricQueries)] := Q;
  end;

begin
  LikesActive := LikesFilterActive;
  Active := LikesActive;
  fLyricQueries := nil;
  for I := 0 to High(fRows) do
  begin
    if Trim(fRows[I].Query) = '' then Continue;
    Active := true;
  end;
  // Search explicit lyric rows first, then the most recent matching All row.
  for I := 0 to High(fRows) do
    if fRows[I].Kind = fltAll then AddQuery(I);
  for I := 0 to High(fRows) do
    if fRows[I].Kind = fltLyrics then AddQuery(I);
  if fPlaylistSearch and (PlaylistMan.CurPlayList = fPlaylist) then
  begin
    PlaylistMan.SetPlayList(fPlaylist, fLastPlayed);
    if not Active then Exit(CatSongs.VisibleSongs);
  end;
  Result := CatSongs.SetFilters(fRows, LikesActive);
  if LikesActive or (fPlaylistSearch and (PlaylistMan.CurPlayList = fPlaylist)) then
  begin
    Result := 0;
    for I := 0 to High(CatSongs.Song) do
    begin
      if CatSongs.Song[I].Visible and
        ((LikesActive and not SongMatchesSyncerLikes(CatSongs.Song[I])) or
         (fPlaylistSearch and (PlaylistMan.CurPlayList = fPlaylist) and
          (PlaylistMan.GetIndexbySongID(I) = -1))) then
        CatSongs.Song[I].Visible := false;
      if CatSongs.Song[I].Visible then Inc(Result);
    end;
    CatSongs.ResetVisibleIndexCache;
  end;
  Result := ScreenSong.LimitJokerSongs(Result);
end;

procedure TScreenSongJumpto.SetVisible(Value: boolean);
begin
  if not Value then
  begin
    CloseSyncerSearch;
    fSyncerPinned := false;
    fSyncerDismissed := true;
    FlushChanges;
  end;
  if not fVisible and Value then OnShow;
  SetTextInput(Value or ((Ini.SongKeyboard = 0) and ScreenSong.FreeListMode));
  fVisible := Value;
end;

procedure TScreenSongJumpto.ResetFilters;
begin
  fLyricQueries := nil;
  CloseSyncerSearch;
  fSyncerPinned := false;
  fSyncerDismissed := false;
  fPending := false;
  fTypingRow := -1;
  fFolderReturn := '';
  // Search rows are temporary. Lockdown freezes the library, not these queries.
  SetLength(fRows, 1);
  fRows[0].Query := '';
  fRows[0].Kind := fltAll;
  fPlaylistSearch := false;
  fPlaylist := -1;
  fFocus := 0; fFirst := 0;
end;

procedure TScreenSongJumpto.SetFolderFilter(const Query: UTF8String);
var I, Row: integer;
begin
  if CatSongs.CatNumShow <> -2 then ResetFilters;
  I := ScreenSong.Interaction;
  if (I >= 0) and (I < Length(CatSongs.Song)) and CatSongs.Song[I].Main then
    fFolderReturn := CatSongs.Song[I].FolderPath;
  Row := -1;
  for I := 0 to High(fRows) do
    if fRows[I].Kind = fltFolder then begin Row := I; Break; end;
  if Row < 0 then
  begin
    Row := Length(fRows); SetLength(fRows, Row + 1);
  end;
  fRows[Row].Kind := fltFolder;
  fRows[Row].Query := FolderQueryValue(NormalizeFolderPath(Query));
  fLastPlayed := ScreenSong.Interaction;
  fPending := true; FlushChanges;
end;

function TScreenSongJumpto.LeaveFolder: boolean;
var I: integer; ReturnPath: UTF8String;
begin
  Result := false;
  ReturnPath := fFolderReturn;
  for I := High(fRows) downto 0 do
    if (fRows[I].Kind = fltFolder) and (fRows[I].Query <> '') then
    begin RemoveRow(I); Result := true; end;
  if Result then
  begin
    fTypingRow := -1;
    fLastPlayed := ScreenSong.Interaction;
    fPending := true; FlushChanges;
    // Restore by path: row removal can rebuild and reorder the category objects.
    for I := 0 to High(CatSongs.Song) do
      if CatSongs.Song[I].Main and CatSongs.Song[I].Visible and
         (CatSongs.Song[I].FolderPath = ReturnPath) then
      begin
        ScreenSong.SkipTo(CatSongs.VisibleIndex(I), I, CatSongs.VisibleSongs);
        ScreenSong.FixSelected;
        ScreenSong.SetScrollRefresh;
        Break;
      end;
    fFolderReturn := '';
  end;
end;

procedure TScreenSongJumpto.OnShow;
var Country: UTF8String; Kind: TSongFilter;
begin
  inherited;
  // The typed query is now an ordinary, editable All row in the full dialog.
  fTypingRow := -1;
  for Kind := Low(TSongFilter) to High(TSongFilter) do
  begin FreeAndNil(fValueCache[Kind].Values); FreeAndNil(fValueCache[Kind].Keys); end;
  fSuggestionContext := #1;
  fSuggestionFocus := false;
  SetLength(fMatches, 0);
  Help.SetHelpID(ID);
  Country := Ini.AgeCountry;
  if Country = '' then Country := Language.Translate('OPTION_VALUE_AGE_DEFAULT');
  Theme.SongJumpto.IType[9] := Language.Translate('SONG_JUMPTO_TYPE10') + ' (' + Country + ')';
  if (CatSongs.CatNumShow <> -2) and not fPending then
  begin
    ResetFilters;
    fPlaylistSearch := (CatSongs.CatNumShow = -3) and (PlaylistMan.CurPlayList <> -1);
    fPlaylist := PlaylistMan.CurPlayList;
    fVisSongs := CatSongs.VisibleSongs;
    Text[0].Text := Format(Theme.SongJumpto.SongsFound, [fVisSongs]);
  end;

  fFocus := High(fRows); fFirst := 0;
  fLastPlayed := ScreenSong.Interaction;
  // Reopening reevaluates flags and keeps the selection inside the results.
  if (CatSongs.CatNumShow = -2) or fPending then
  begin
    fPending := true;
    FlushChanges;
  end;
  RefreshRows;
end;

procedure TScreenSongJumpto.SetSearchText(const Query: UTF8String);
begin
  Visible := true;
  SetLength(fRows, 1);
  fRows[0].Kind := fltAll;
  fRows[0].Query := Query;
  fFocus := 0;
  fFirst := 0;
  Changed;
end;

function TScreenSongJumpto.Draw: boolean;
var I: integer; X, Y, W, H, Z: real;
  procedure Outline(B: integer);
  begin
    if not Button[B].Visible or not Button[B].Selected or
      (Theme.SongJumpto.FocusWidth <= 0) or (Theme.SongJumpto.FocusAlpha <= 0) then Exit;
    X := Button[B].X; Y := Button[B].Y; W := Button[B].W; H := Button[B].H;
    Z := Button[B].Z + 0.003;
    Renderer.DrawLine(X, Y, X+W, Y, Z, Theme.SongJumpto.FocusWidth, Theme.SongJumpto.FocusColor.R,
      Theme.SongJumpto.FocusColor.G, Theme.SongJumpto.FocusColor.B, Theme.SongJumpto.FocusAlpha);
    Renderer.DrawLine(X+W, Y, X+W, Y+H, Z, Theme.SongJumpto.FocusWidth, Theme.SongJumpto.FocusColor.R,
      Theme.SongJumpto.FocusColor.G, Theme.SongJumpto.FocusColor.B, Theme.SongJumpto.FocusAlpha);
    Renderer.DrawLine(X+W, Y+H, X, Y+H, Z, Theme.SongJumpto.FocusWidth, Theme.SongJumpto.FocusColor.R,
      Theme.SongJumpto.FocusColor.G, Theme.SongJumpto.FocusColor.B, Theme.SongJumpto.FocusAlpha);
    Renderer.DrawLine(X, Y+H, X, Y, Z, Theme.SongJumpto.FocusWidth, Theme.SongJumpto.FocusColor.R,
      Theme.SongJumpto.FocusColor.G, Theme.SongJumpto.FocusColor.B, Theme.SongJumpto.FocusAlpha);
  end;
begin
  UpdateFilter;
  UpdateSuggestions;
  if not fVisible then Exit(true);
  if fLockShortcutPending and (ShortcutModState and KMOD_ALT = 0) then
  begin
    fLockShortcutPending := false;
    FlushChanges;
    ToggleLibraryLockdown;
    fSuggestionContext := #1;
  end;
  if LikesFilterActive and not Assigned(fLikedCharts) then
  begin
    if Assigned(fLikesRequest) then Text[0].Text := Language.Translate('SYNCER_SEARCHING')
    else Text[0].Text := Language.Translate('SYNCER_CONNECTION_FAILED');
  end
  else if TSyncerClient.Enabled then
  begin
    if fVisSongs = 0 then Text[0].Text := Theme.SongJumpto.NoSongsFound
    else Text[0].Text := Format(Theme.SongJumpto.SongsFound, [fVisSongs]);
    if CanSearchSyncer then
    begin
      if fSyncerMode then Text[0].Text := fSyncerMessage
      else Text[0].Text := Text[0].Text + '   ' + Language.Translate('EXTERNAL_SONG_SEARCH_HINT');
      if fFocus = Length(fRows) + 2 then Text[0].Text := '> ' + Text[0].Text;
    end;
  end;
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  Result := inherited Draw;
  for I := 0 to FILTER_SLOTS - 1 do
  begin
    Outline(fInputs[I]);
  end;
  for I := 0 to 3 do Outline(fActions[I]);
  DrawSuggestions;
  fFooter.DrawFG;
  // Theme-positioned pushpin opens the saved filter sets.
  X := Button[fActions[0]].X + Button[fActions[0]].W * 0.2;
  Y := Button[fActions[0]].Y + Button[fActions[0]].H * 0.15;
  W := Button[fActions[0]].W * 0.6;
  H := Button[fActions[0]].H * 0.7;
  Z := Button[fActions[0]].Z + 0.004;
  Renderer.DrawQuad(X, Y, Z, W, H * 0.18, 0.9, 0.9, 0.9, 1);
  Renderer.DrawLine(X+W*0.25, Y+H*0.18, X+W*0.2, Y+H*0.6, Z, 2, 0.9, 0.9, 0.9, 1);
  Renderer.DrawLine(X+W*0.75, Y+H*0.18, X+W*0.8, Y+H*0.6, Z, 2, 0.9, 0.9, 0.9, 1);
  Renderer.DrawLine(X, Y+H*0.6, X+W, Y+H*0.6, Z, 2, 0.9, 0.9, 0.9, 1);
  Renderer.DrawLine(X+W*0.5, Y+H*0.6, X+W*0.5, Y+H, Z, 2, 0.9, 0.9, 0.9, 1);
  if Assigned(fLockIcons) then
  begin
    fLockIcons.Statics[0].Texture.X := Button[fActions[3]].X + Theme.SongJumpto.LockedIcon.X;
    fLockIcons.Statics[0].Texture.Y := Button[fActions[3]].Y + Theme.SongJumpto.LockedIcon.Y;
    fLockIcons.Statics[1].Texture.X := Button[fActions[3]].X + Theme.SongJumpto.UnlockedIcon.X;
    fLockIcons.Statics[1].Texture.Y := Button[fActions[3]].Y + Theme.SongJumpto.UnlockedIcon.Y;
    fLockIcons.Statics[0].Visible := LibraryLockdown.Active;
    fLockIcons.Statics[1].Visible := not LibraryLockdown.Active;
    fLockIcons.DrawFG;
    Exit;
  end;
  // A simple vector padlock remains crisp at any screen scale.
  X := Button[fActions[3]].X + Button[fActions[3]].W * 0.25;
  Y := Button[fActions[3]].Y + Button[fActions[3]].H * 0.48;
  W := Button[fActions[3]].W * 0.5;
  H := Button[fActions[3]].H * 0.35;
  Z := Button[fActions[3]].Z + 0.004;
  Renderer.DrawQuad(X, Y, Z, W, H, 0.9, 0.9, 0.9, 1);
  Renderer.DrawQuad(X+W*0.45, Y+H*0.25, Z+0.001, W*0.1, H*0.5, 0.1, 0.1, 0.1, 1);
  Renderer.DrawLine(X+W*0.2, Y, X+W*0.2, Y-H*0.8, Z, 2, 0.9, 0.9, 0.9, 1);
  Renderer.DrawLine(X+W*0.2, Y-H*0.8, X+W*0.8, Y-H*0.8, Z, 2, 0.9, 0.9, 0.9, 1);
  if LibraryLockdown.Active then
    Renderer.DrawLine(X+W*0.8, Y-H*0.8, X+W*0.8, Y, Z, 2, 0.9, 0.9, 0.9, 1);
end;

function TScreenSongJumpto.SuggestionPrefix: UTF8String;
var Q: UTF8String; I: integer;
begin
  Result := '';
  if (fFocus >= Length(fRows)) or (fRows[fFocus].Kind <> fltAge) then Exit;
  Q := Trim(Copy(fRows[fFocus].Query, FilterTermStart(fRows[fFocus].Query, false), MaxInt));
  I := Pos(':', Q);
  if I > 0 then begin Result := Copy(Q, 1, I); Delete(Q, 1, I); end;
  while (Q <> '') and (Q[1] in ['<', '>', '=']) do
  begin Result := Result + Q[1]; Delete(Q, 1, 1); end;
end;

procedure TScreenSongJumpto.UpdateSuggestions;
var Context, Query, Value, Region, Key, Term: UTF8String;
  I, J, K, Age: integer; Song: TSong;
  Seen, Parts, Ranked, Ordered: TStringList; Lookup: TFPHashList; Mask: TSongFilterMask;
  Kind: TSongFilter;
  Feature: TSongFeature;
  FeatureCounts: TFeatureCounts;
  procedure AddValue(const Raw: UTF8String);
  var V, Folded: UTF8String; N: integer;
  begin
    V := Trim(Raw);
    Folded := LowerCase(TransliterateToASCII(V));
    if (V = '') or (Seen.IndexOf(Folded) >= 0) then Exit;
    Seen.Add(Folded);
    N := integer(PtrUInt(Lookup.Find(SHA1Print(SHA1String(Folded))))) - 1;
    if N < 0 then
    begin
      N := fValues.AddObject(V, TObject(PtrInt(1)));
      Lookup.Add(SHA1Print(SHA1String(Folded)), Pointer(PtrUInt(N + 1)));
    end
    else fValues.Objects[N] := TObject(PtrInt(fValues.Objects[N]) + 1);
  end;
begin
  if (fFocus >= Length(fRows)) or (fRows[fFocus].Kind in [fltAll, fltLyrics, fltSyncerLikes]) then
  begin fSuggestionFocus := false; fSuggestionContext := #1; SetLength(fMatches, 0); Exit; end;
  Kind := fRows[fFocus].Kind;
  Region := Ini.AgeCountry;
  Query := fRows[fFocus].Query;
  if Kind = fltAge then
  begin
    Term := Copy(Query, FilterTermStart(Query, false), MaxInt);
    I := Pos(':', Term);
    if I > 0 then Region := UpperCase(Trim(Copy(Term, 1, I - 1)));
  end;
  Context := IntToStr(Ord(Kind)) + ':' + Region + ':' +
    IntToStr(Ord(LibraryLockdown.Active)) + ':' + IntToStr(Length(CatSongs.Song));
  if LikesFilterActive then Context := Context + '|likes:' + IntToStr(fLikesRevision);
  for I := 0 to High(fRows) do
    if (I <> fFocus) and (Trim(fRows[I].Query) <> '') then Context := Context + '|' + IntToStr(Ord(fRows[I].Kind)) +
      ':' + IntToStr(Length(fRows[I].Query)) + ':' + fRows[I].Query;
  if Context <> fSuggestionContext then
  begin
    fSuggestionQuery := #1;
    fSuggestionContext := Context;
    fSuggestionFocus := false;
  end;
  if (fValueCache[Kind].Values = nil) or (Context <> fValueCache[Kind].Context) then
  begin
    FreeAndNil(fValueCache[Kind].Values);
    FreeAndNil(fValueCache[Kind].Keys);
    fValueCache[Kind].Values := TStringList.Create;
    fValueCache[Kind].Keys := TStringList.Create;
    fValues := fValueCache[Kind].Values;
    fSuggestionFocus := false;
    fSuggestionQuery := #1;
    Seen := TStringList.Create;
    Parts := TStringList.Create;
    Lookup := TFPHashList.Create;
    Ranked := TStringList.Create;
    Ordered := TStringList.Create;
    try
      FillChar(FeatureCounts, SizeOf(FeatureCounts), 0);
      Mask := CatSongs.FilterMask(fRows, fFocus);
      if LikesFilterActive then
        for I := 0 to High(Mask) do
          Mask[I] := Mask[I] and SongMatchesSyncerLikes(CatSongs.Song[I]);
      for I := 0 to High(CatSongs.Song) do
      begin
        Song := CatSongs.Song[I];
        if not Mask[I] then Continue;
        if fPlaylistSearch and (PlaylistMan.CurPlayList = fPlaylist) and
          (PlaylistMan.GetIndexbySongID(I) = -1) then Continue;
        Seen.Clear;
        Value := '';
        case Kind of
          fltTitle: Value := Song.Title;
          fltArtist: Value := Song.Artist;
          fltLanguage: Value := Song.Language;
          fltEdition: Value := Song.Edition;
          fltGenre: Value := Song.Genre;
          fltYear: if Song.Year > 0 then Value := IntToStr(Song.Year);
          fltCreator: Value := Song.Creator;
          fltTags: Value := Song.Tags;
          fltVoices: Value := IntToStr(Song.VoiceCount);
          fltFeatures:
            begin
              for Feature in Song.Features do Inc(FeatureCounts[Feature]);
              Continue;
            end;
          fltProblem: if GetSongProblems.IsFlagged(Song.Path.Append(Song.FileName)) then
            Value := 'yes' else Value := 'no';
          fltFolder:
            begin
              Parts.Clear; AddFolderChoices(Song.FolderPath, Ini.FolderFiltering, Parts);
              for J := 0 to Parts.Count - 1 do
              begin
                AddValue(FolderQueryValue(Parts[J]));
                Value := Copy(Parts[J], 1, Length(Parts[J]) - 1);
                Value := Copy(Value, LastDelimiter('/', Value) + 1, MaxInt);
                AddValue(FolderQueryValue(Value));
              end;
              Continue;
            end;
          fltAge: begin Age := AgeForRegion(Song.AgeRaw, Region);
            if Age < 0 then Value := '?' else Value := IntToStr(Age); end;
        end;
        if Kind in [fltLanguage, fltEdition, fltGenre, fltTags] then
        begin
          Parts.StrictDelimiter := true;
          Parts.QuoteChar := #0;
          Parts.Delimiter := ',';
          Parts.DelimitedText := StringReplace(Value, ';', ',', [rfReplaceAll]);
          for J := 0 to Parts.Count - 1 do AddValue(Parts[J]);
        end
        else AddValue(Value);
      end;
      if Kind = fltFeatures then
        for Feature := Low(TSongFeature) to High(TSongFeature) do
          if FeatureCounts[Feature] > 0 then
            fValues.AddObject(SongFeatureName(Feature), TObject(PtrInt(FeatureCounts[Feature])));
      for I := 0 to fValues.Count - 1 do
        Ranked.AddObject(Format('%.10d', [MaxInt - PtrInt(fValues.Objects[I])]) + ':' +
          LowerCase(TransliterateToASCII(fValues[I])) + ':' + fValues[I], TObject(PtrInt(I)));
      Ranked.Sort;
      for I := 0 to Ranked.Count - 1 do
      begin
        J := PtrInt(Ranked.Objects[I]);
        Ordered.AddObject(fValues[J], fValues.Objects[J]);
        fValueCache[Kind].Keys.Add(LowerCase(TransliterateToASCII(fValues[J])));
      end;
      fValues.Assign(Ordered);
      fValueCache[Kind].Context := Context;
    finally
      Seen.Free; Parts.Free; Lookup.Free; Ranked.Free; Ordered.Free;
    end;
    fSuggestionIndex := 0;
    fSuggestionFirst := 0;
  end;
  fValues := fValueCache[Kind].Values;
  fValueKeys := fValueCache[Kind].Keys;
  if fSuggestionQuery = Query then Exit;
  fSuggestionQuery := Query;
  SetLength(fMatches, 0);
  fSuggestionFirst := 0;
  fSuggestionIndex := 0;
  Query := Copy(Query, FilterTermStart(Query, Kind in [fltYear, fltVoices], Kind = fltFolder), MaxInt);
  if Kind = fltAge then Delete(Query, 1, Length(SuggestionPrefix));
  Query := LowerCase(TransliterateToASCII(Trim(Query)));
  SetLength(fMatches, fValues.Count);
  K := 0;
  for I := 0 to fValues.Count - 1 do
  begin
    Key := fValueKeys[I];
    if ((Kind = fltFolder) and (Pos(Query, Key) > 0)) or
       ((Kind <> fltFolder) and MatchesFilterTerms(Key, Query, false)) then
    begin
      fMatches[K] := I;
      Inc(K);
    end;
  end;
  SetLength(fMatches, K);
  fSuggestionIndex := EnsureRange(fSuggestionIndex, 0, Max(0, High(fMatches)));
  if Length(fMatches) = 0 then fSuggestionFocus := false;
end;

procedure TScreenSongJumpto.AcceptSuggestion;
begin
  if (fFocus >= Length(fRows)) or (fSuggestionIndex < 0) or
    (fSuggestionIndex >= Length(fMatches)) then Exit;
  fRows[fFocus].Query := CompleteFilterTerm(fRows[fFocus].Query,
    SuggestionPrefix + fValues[fMatches[fSuggestionIndex]], fRows[fFocus].Kind in [fltYear, fltVoices], fRows[fFocus].Kind = fltFolder);
  Changed;
  FlushChanges;
end;

procedure TScreenSongJumpto.DrawSyncerResults;
var
  I, N, Rows: integer;
  RowY, Right, Width, Left, ListWidth, RowH: single;
  LabelText: UMenuText.TText;
  Hint: TThemeText;

  procedure Caption(const Value: UTF8String; X, Y, W, Size: single; Bold: boolean = false;
    Align: integer = 0);
  begin
    LabelText.X := X;
    LabelText.Y := Y;
    LabelText.Style := Ord(Bold);
    LabelText.Size := Size;
    LabelText.Align := Align;
    LabelText.SingleLineWidth := W;
    LabelText.Text := Value;
    LabelText.Draw;
  end;

begin
  if not Assigned(fSyncerFooter) then
  begin
    fSyncerFooter := TMenu.Create;
    for I := 0 to High(Theme.Song.ModernFooter) do
    begin
      Hint := Theme.Song.ModernFooter[I];
      case I of
        0: Hint.Text := '**[F6]**   ' + Language.Translate('SYNCER_LOCAL');
        1, 2: ;
        3: Hint.Text := '**[Esc]**   ' + Language.Translate('SING_LEGEND_ESC');
        else Continue;
      end;
      fSyncerFooter.AddKeyHint(Hint);
    end;
  end;
  fSyncerFooter.DrawFG;
  Left := RenderW * SyncerLeft;
  Right := RenderW - Left;
  ListWidth := Right - Left;
  RowH := RenderH * SyncerRowHeight;
  Rows := Min(SyncerPageSize, Length(fSyncerResults));
  if Rows > 0 then
    fSyncerFirst := EnsureRange(fSyncerFirst, Max(0, fSyncerIndex - Rows + 1), fSyncerIndex);
  LabelText := UMenuText.TText.Create;
  try
    LabelText.Font := Theme.Song.SearchText.Font;
    LabelText.Z := 0.98;
    LabelText.ColR := Theme.Song.SearchText.ColR;
    LabelText.ColG := Theme.Song.SearchText.ColG;
    LabelText.ColB := Theme.Song.SearchText.ColB;
    Caption(Language.Translate('SYNCER_SECTION'), Left, 15, RenderW * 0.35, 32, true);
    if Length(fSyncerResults) > 0 then
      Caption(Format('%d / %d', [fSyncerIndex + 1, Length(fSyncerResults)]), Right, RenderH * SyncerTop - 30, 120, 21, false, 2);
    if fSyncerMessage <> '' then
      Caption(fSyncerMessage, Left, RenderH * SyncerTop - 30, ListWidth - 125, 22)
    else if fVisSongs = 0 then
      Caption(Language.Translate('SYNCER_NO_LOCAL'), Left, RenderH * SyncerTop - 30, ListWidth - 125, 21);
    for I := 0 to Rows - 1 do
    begin
      N := fSyncerFirst + I;
      RowY := RenderH * SyncerTop + I * RowH;
      with Theme.Song.SearchPanel do
        Renderer.DrawQuad(Left, RowY, 0.5, ListWidth, RowH - 2, ColR, ColG, ColB, Alpha * 0.77);
      Width := ListWidth - 216;
      if N = fSyncerIndex then
      begin
        with Theme.SongJumpto.FocusColor do
        begin
          Renderer.DrawQuad(Left, RowY, 0.51, ListWidth, RowH - 2, R, G, B, 0.35);
          Renderer.DrawQuad(Left, RowY, 0.52, 4, RowH - 2, R, G, B, 1);
        end;
        if fSyncerDownloadID = 0 then
        begin
          LabelText.InlineMarkup := true;
          LabelText.KeyHintRowHeight := 26;
          Caption('**[Enter]**   ' + Language.Translate('SYNCER_DOWNLOAD'), Right - 18, RowY + 20, 175, 22, false, 2);
          LabelText.InlineMarkup := false;
          LabelText.KeyHintRowHeight := 0;
        end;
      end;
      if (fSyncerResults[N].Language <> '') or (fSyncerResults[N].Creator <> '') then
      begin
        Width := Width - 120;
        LabelText.Alpha := 0.85;
        Caption(fSyncerResults[N].Language, Left + Width + 35, RowY + 8, 118, 20);
        Caption(fSyncerResults[N].Creator, Left + Width + 35, RowY + 34, 118, 19);
        LabelText.Alpha := 1;
      end;
      Caption(fSyncerResults[N].Artist, Left + 16, RowY + 4, Width, 25, true);
      Caption(fSyncerResults[N].Title, Left + 16, RowY + 33, Width, 22);
    end;
  finally
    LabelText.Free;
  end;
end;

procedure TScreenSongJumpto.DrawSuggestions;
var I, N, S, MaxRows: integer; B: TThemeButton; H, Margin, Top, Bottom, LeftWidth: single;
begin
  fSuggestionRows := 0;
  if (Length(fMatches) = 0) or (Length(Statics) = 0) or
    (Length(fSuggestions.Statics) = 0) then Exit;
  Margin := Theme.SongJumpto.SuggestionMargin;
  fSuggestionX := Statics[0].Texture.X + Statics[0].Texture.W + Theme.SongJumpto.SuggestionGap;
  fSuggestionW := Min(Theme.SongJumpto.SuggestionWidth, RenderW - Margin - fSuggestionX);
  if fSuggestionW < 80 then
  begin
    LeftWidth := Statics[0].Texture.X - Theme.SongJumpto.SuggestionGap;
    fSuggestionW := Min(Theme.SongJumpto.SuggestionWidth, LeftWidth - Margin);
    if fSuggestionW < 80 then Exit;
    fSuggestionX := LeftWidth - fSuggestionW;
  end;
  Top := Margin;
  Bottom := RenderH - Margin;
  for I := 0 to High(fFooter.Statics) do
    with fFooter.Statics[I].Texture do
      if (H > 0) and (Y >= 0) and (Y < RenderH) then
        if Y < RenderH / 2 then Top := Max(Top, Y + H + Margin)
        else Bottom := Min(Bottom, Y - Margin);
  for I := 0 to High(fFooter.Text) do
    with fFooter.Text[I] do
      if (Size > 0) and (Y >= 0) and (Y < RenderH) then
        if Y < RenderH / 2 then Top := Max(Top, Y + Size + Margin)
        else Bottom := Min(Bottom, Y - Margin);
  MaxRows := Floor((Bottom - Top) / Theme.SongJumpto.SuggestionRowHeight);
  if MaxRows < 1 then begin fSuggestionRows := 0; Exit; end;
  fSuggestionRows := Min(Length(fMatches), MaxRows);
  H := fSuggestionRows * Theme.SongJumpto.SuggestionRowHeight;
  S := EnsureRange(fFocus - fFirst, 0, FILTER_SLOTS - 1);
  fSuggestionY := EnsureRange(Button[fInputs[S]].Y, Top, Max(Top, Bottom - H));
  if fSuggestionFocus then
  begin
    if fSuggestionIndex < fSuggestionFirst then fSuggestionFirst := fSuggestionIndex;
    if fSuggestionIndex >= fSuggestionFirst + fSuggestionRows then
      fSuggestionFirst := fSuggestionIndex - fSuggestionRows + 1;
  end;
  fSuggestionFirst := EnsureRange(fSuggestionFirst, 0, Max(0, Length(fMatches) - fSuggestionRows));
  fSuggestions.Statics[0].Texture.X := fSuggestionX;
  fSuggestions.Statics[0].Texture.Y := fSuggestionY;
  fSuggestions.Statics[0].Texture.W := fSuggestionW;
  fSuggestions.Statics[0].Texture.H := H;
  while fSuggestions.RowCount < fSuggestionRows do
  begin
    B := Theme.SongJumpto.SuggestionButton;
    B.Fade := false;
    B.Reflection := false;
    B.W := Round(fSuggestionW); B.SelectW := B.W;
    B.H := Theme.SongJumpto.SuggestionRowHeight; B.SelectH := B.H;
    fSuggestions.AddButton(B);
  end;
  for I := 0 to fSuggestions.RowCount - 1 do
  begin
    fSuggestions.Row(I).Visible := I < fSuggestionRows;
    if I >= fSuggestionRows then Continue;
    N := fMatches[fSuggestionFirst + I];
    with fSuggestions.Row(I) do
    begin
      X := fSuggestionX; Y := fSuggestionY + I * Theme.SongJumpto.SuggestionRowHeight;
      W := fSuggestionW; SelectW := W;
      Selected := fSuggestionFocus and (fSuggestionFirst + I = fSuggestionIndex);
      Text[0].W := W - 8;
      Text[0].H := Theme.SongJumpto.SuggestionRowHeight;
      Text[0].Writable := false;
      Text[0].Text := fValues[N] + ' (' + IntToStr(PtrInt(fValues.Objects[N])) + ')';
    end;
  end;
  fSuggestions.DrawFG;
  if Length(fMatches) > fSuggestionRows then
    Renderer.DrawLine(fSuggestionX + fSuggestionW - 3,
      fSuggestionY + H * fSuggestionFirst / Length(fMatches),
      fSuggestionX + fSuggestionW - 3,
      fSuggestionY + H * (fSuggestionFirst + fSuggestionRows) / Length(fMatches),
      Theme.SongJumpto.SuggestionPanel.Z + 0.004, 2,
      Theme.SongJumpto.FocusColor.R, Theme.SongJumpto.FocusColor.G,
      Theme.SongJumpto.FocusColor.B, Theme.SongJumpto.FocusAlpha);
end;

procedure TScreenSongJumpto.SetTextFound(Count: cardinal; SelectedSong: TSong);
var I, NewSelection: integer;
begin
  if Count = 0 then
    Text[0].Text := Theme.SongJumpto.NoSongsFound
  else
    Text[0].Text := Format(Theme.SongJumpto.SongsFound, [Count]);

  if FilterSummary = '' then
    ScreenSong.HideCatTL
  else
    ScreenSong.ShowCatTLCustom(Format(Theme.SongJumpto.CatText, [FilterSummary]));

  //Set visSongs
  fVisSongs := Count;

  // Keep the current song if it still matches; otherwise choose the first result.
  NewSelection := -1;
  for I := 0 to High(CatSongs.Song) do
    if CatSongs.Song[I].Visible then
    begin
      if NewSelection = -1 then NewSelection := I;
      if CatSongs.Song[I] = SelectedSong then
      begin
        NewSelection := I;
        Break;
      end;
    end;
  if NewSelection >= 0 then
  begin
    if TSongMenuMode(Ini.SongMenu) in [smChessboard, smList] then
      ScreenSong.SkipTo(CatSongs.VisibleIndex(NewSelection), NewSelection, Count)
    else
      ScreenSong.Interaction := NewSelection;
  end
  else
  begin
    ScreenSong.ClearSelection;
    ScreenSong.ChessboardMinLine := 0;
    ScreenSong.ListMinLine := 0;
  end;
  ScreenSong.FixSelected;

  ScreenSong.SetScrollRefresh;

  //Play Correct Music
  if (ScreenSong.Interaction <> fLastPlayed) or (CatSongs.VisibleSongs = 0) then
  begin
    if (CatSongs.VisibleSongs > 0) then
      fLastPlayed := ScreenSong.Interaction
    else
      fLastPlayed := -1;

    ScreenSong.ChangeMusic;
  end;
end;

end.
