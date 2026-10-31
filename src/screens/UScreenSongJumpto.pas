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

uses UDocumentUI, UFilterPresets, UMenu, USongs, USong, UThemes, sdl2, SysUtils, Classes, UMenuButton;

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
    DocumentUI: TDocumentUI;
    fDocumentDirty, fDocumentReveal: boolean;
    fDocumentSuggestionKey, fDocumentFound: UTF8String;
    fDocumentFocus, fDocumentSuggestion, fDocumentFirst, fDocumentCount: integer;
    fDocumentSuggestionFocus: boolean;
    fVisible, fPlaylistSearch, fLockShortcutPending: boolean;
    fFooter, fLockIcons: TMenu;
    fSuggestions: TFilterSuggestionMenu;
    fValues, fValueKeys: TStringList;
    fValueCache: array[TSongFilter] of TSuggestionCache;
    fMatches: array of integer;
    fSuggestionContext, fSuggestionQuery: UTF8String;
    fSuggestionFocus, fPending: boolean;
    fChangedTick: cardinal;
    fSuggestionIndex, fSuggestionFirst, fSuggestionRows: integer;
    fSuggestionX, fSuggestionY, fSuggestionW: single;
    fLastPlayed, fVisSongs, fFocus, fFirst, fPlaylist: integer;
    fRows: TSongFilterRows;
    fTypingRow: integer;
    fPresetNames: TFilterPresetNames;
    fPresetName: UTF8String;
    fFolderReturn: UTF8String;
    fPresetPage: integer;
    fSlotKinds: array[0..FILTER_SLOTS-1] of integer;
    fInputs, fCategories: array[0..FILTER_SLOTS-1] of integer;
    fActions: array[0..3] of integer;
    function GetTypingQuery: UTF8String;
    function CategoryCaption(Kind: TSongFilter): UTF8String;
    procedure SyncDocument;
    function ParseDocumentMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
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
    function FilterSummary: UTF8String;
    procedure RefreshRows;
    procedure Changed;
    procedure AddRow;
    procedure RemoveRow(Index: integer);
    procedure ActivateAction(Action: integer);
    procedure MoveFocus(Direction: integer);
  public
    procedure UpdateFilter;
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
    property TypingQuery: UTF8String read GetTypingQuery;
    function Draw: boolean; override;
    property Visible: boolean read fVisible write SetVisible;

  end;

implementation

uses UFolderFilter, Math, USongProblems, UCommon, UDisplay, UFiles, UMusic, UGraphic, ULibraryLockdown, ULockdownUI,
  UHelp, UIni, ULanguage, ULog, UMain, UParty, URenderer, UPlaylist,
  UScreenSong, UUnicodeUtils, UPath, UMenuInteract, UMenuText, UAge, UFilterTerms, Contnrs, sha1, UPlatform, UPathUtils, UScreenPopup;

const
  ID = 'ID_016';
  uiSongSearchRole = 'song-search';
  uiSearchRow = 'search.row';
  uiSearchCategoryPrevious = 'search.category.previous';
  uiSearchCategoryNext = 'search.category.next';
  uiSearchSuggestion = 'search.suggestion';
  uiSearchPresets = 'search.presets';
  uiSearchClear = 'search.clear';
  uiSearchLock = 'search.lock';
  uiSearchClose = 'search.close';
  uiSearchAdd = 'search.add';
  uiSearchRemove = 'search.remove';


function TScreenSongJumpto.CategoryCaption(Kind: TSongFilter): UTF8String;
var Country: UTF8String;
begin
  if DocumentUI = nil then Exit(Theme.SongJumpto.IType[Ord(Kind)]);
  Result := Language.Translate('SONG_JUMPTO_TYPE' + IntToStr(Ord(Kind) + 1));
  if Kind = fltAge then
  begin
    Country := Ini.AgeCountry;
    if Country = '' then Country := Language.Translate('OPTION_VALUE_AGE_DEFAULT');
    Result := Result + ' (' + Country + ')';
  end;
end;

procedure TScreenSongJumpto.SyncDocument;
var
  I, N, First, Count, Capacity: integer;
  Prefix, SuggestionKey, FocusID: UTF8String;
  View, Measure, RowsView, RowsMeasure: TDocumentRegion;
  Position, ScrollRange, Top, RowHeight, RowsTop: single;
  SuggestionsChanged, FocusChanged: boolean;
  Kind: TSongFilter;
begin
  DocumentUI.SetModel('search.rowCount', IntToStr(Length(fRows)), 1);
  DocumentUI.SetModel('search.categoryCount', IntToStr(Ord(High(TSongFilter)) + 1), 1);
  DocumentUI.SetModel('search.focus', IntToStr(fFocus), 1);
  DocumentUI.SetModel('search.suggestionFocus', IntToStr(Ord(fSuggestionFocus)), 2);
  DocumentUI.SetModel('search.suggestionSelected', IntToStr(fSuggestionIndex), 1);
  DocumentUI.SetModel('search.suggestionTotal', IntToStr(Length(fMatches)), 1);
  DocumentUI.SetModel('search.locked', IntToStr(Ord(LibraryLockdown.Active)), 2);
  {$IFDEF DARWIN}DocumentUI.SetModel('search.macAlt', '1', 2);{$ELSE}DocumentUI.SetModel('search.macAlt', '0', 2);{$ENDIF}
  DocumentUI.SetValue('search.found', fDocumentFound);
  if LibraryLockdown.Active then DocumentUI.SetValue('search.lockLabel', Language.Translate('FILTER_UNLOCK'))
  else DocumentUI.SetValue('search.lockLabel', Language.Translate('FILTER_LOCK'));
  if fDocumentDirty then
  begin
    DocumentUI.SetArray('search.categories', Ord(High(TSongFilter)) + 1);
    for Kind := Low(TSongFilter) to High(TSongFilter) do
    begin
      Prefix := 'search.categories[' + IntToStr(Ord(Kind)) + '].';
      DocumentUI.SetModel(Prefix + 'id', IntToStr(Ord(Kind)), 1);
      DocumentUI.SetModel(Prefix + 'caption', CategoryCaption(Kind));
    end;
    DocumentUI.SetArray('search.rows', Length(fRows));
    for I := 0 to High(fRows) do
    begin
      Prefix := 'search.rows[' + IntToStr(I) + '].';
      DocumentUI.SetModel(Prefix + 'id', IntToStr(I), 1);
      DocumentUI.SetModel(Prefix + 'kind', IntToStr(Ord(fRows[I].Kind)), 1);
      DocumentUI.SetModel(Prefix + 'category', CategoryCaption(fRows[I].Kind));
      DocumentUI.SetModel(Prefix + 'query', fRows[I].Query);
    end;
    fDocumentDirty := false;
  end;
  SuggestionKey := fSuggestionContext + #0 + fSuggestionQuery + #0 + IntToStr(Length(fMatches));
  SuggestionsChanged := SuggestionKey <> fDocumentSuggestionKey;
  if SuggestionsChanged then
  begin
    fDocumentSuggestionKey := SuggestionKey;
    DocumentUI.ScrollTo('search-suggestions', 0);
  end;
  DocumentUI.PrepareLayout;
  if fDocumentReveal and (fFocus < Length(fRows)) then
  begin
    DocumentUI.Reveal('search-row-' + IntToStr(fFocus));
    DocumentUI.Reveal('search-caret-' + IntToStr(fFocus));
    fDocumentReveal := false;
  end;
  RowsTop := 0;
  if DocumentUI.Region('search-rows', RowsView) and DocumentUI.Region('search-row-measure', RowsMeasure) and
      (RowsMeasure.H > 0) then
    RowsTop := DocumentUI.ScrollPosition('search-rows') * Max(0, Length(fRows) * RowsMeasure.H - RowsView.H) / RowsMeasure.H;
  DocumentUI.SetModel('search.focusSlot', IntToStr(fFocus - Floor(RowsTop)), 1);
  First := 0; Count := 0;
  if (Length(fMatches) > 0) and DocumentUI.Region('search-suggestions', View) and
      DocumentUI.Region('search-suggestion-measure', Measure) and (Measure.H > 0) then
  begin
    RowHeight := Measure.H;
    Capacity := Max(1, Ceil(View.H / RowHeight) + 2);
    ScrollRange := Max(0, Length(fMatches) * RowHeight - View.H);
    Position := DocumentUI.ScrollPosition('search-suggestions');
    Top := Position * ScrollRange;
    if fSuggestionFocus and ((fDocumentSuggestion <> fSuggestionIndex) or SuggestionsChanged) then
    begin
      if fSuggestionIndex * RowHeight < Top then Top := fSuggestionIndex * RowHeight
      else if (fSuggestionIndex + 1) * RowHeight > Top + View.H then Top := (fSuggestionIndex + 1) * RowHeight - View.H;
      Top := EnsureRange(Top, 0, ScrollRange);
      if ScrollRange > 0 then DocumentUI.ScrollTo('search-suggestions', Top / ScrollRange);
    end;
    First := EnsureRange(Floor(Top / RowHeight), 0, High(fMatches));
    Count := Min(Capacity, Length(fMatches) - First);
  end;
  DocumentUI.SetModel('search.suggestionFirst', IntToStr(First), 1);
  if SuggestionsChanged or (fDocumentFirst <> First) or (fDocumentCount <> Count) then
  begin
    fDocumentFirst := First; fDocumentCount := Count;
    DocumentUI.SetArray('search.suggestions', Count);
    for I := 0 to Count - 1 do
    begin
      N := fMatches[First + I];
      Prefix := 'search.suggestions[' + IntToStr(I) + '].';
      DocumentUI.SetModel(Prefix + 'id', IntToStr(First + I), 1);
      DocumentUI.SetModel(Prefix + 'value', fValues[N]);
      DocumentUI.SetModel(Prefix + 'count', IntToStr(PtrInt(fValues.Objects[N])), 1);
    end;
  end;
  FocusChanged := (fDocumentFocus <> fFocus) or (fDocumentSuggestionFocus <> fSuggestionFocus) or
    (fSuggestionFocus and (fDocumentSuggestion <> fSuggestionIndex));
  if FocusChanged then
  begin
    if fSuggestionFocus then FocusID := 'search-suggestion-' + IntToStr(fSuggestionIndex)
    else if fFocus < Length(fRows) then FocusID := 'search-input-' + IntToStr(fFocus)
    else case fFocus - Length(fRows) of
      0: FocusID := 'search-presets';
      1: FocusID := 'search-clear';
      3: FocusID := 'search-lock';
      else FocusID := '';
    end;
    if FocusID <> '' then DocumentUI.Focus(FocusID);
    fDocumentFocus := fFocus;
    fDocumentSuggestionFocus := fSuggestionFocus;
    fDocumentSuggestion := fSuggestionIndex;
  end;
end;

function TScreenSongJumpto.ParseDocumentMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var Action, Target: UTF8String; Index, Capacity, First: integer;
  View, Measure: TDocumentRegion; Position, Range, Step: single;
begin
  Result := true;
  if RightMbESC and (MouseButton = SDL_BUTTON_RIGHT) and BtnDown then begin Visible := false; Exit; end;
  // Song selection forwards render-space coordinates to its extensions.
  X := Round(X * ScreenW / RenderW); Y := Round(Y * ScreenH / RenderH);
  if MouseButton = SDL_BUTTON_LEFT then DocumentUI.Mouse(X, Y, 0, BtnDown)
  else DocumentUI.Mouse(X, Y);
  if BtnDown and ((MouseButton = SDL_BUTTON_WHEELUP) or (MouseButton = SDL_BUTTON_WHEELDOWN)) then
  begin
    if DocumentUI.Region('search-suggestions', View) and
        (X >= View.X * ScreenW / RenderW) and (X < (View.X + View.W) * ScreenW / RenderW) and
        (Y >= View.Y * ScreenH / RenderH) and (Y < (View.Y + View.H) * ScreenH / RenderH) then
    begin
      fSuggestionFocus := false;
      if MouseButton = SDL_BUTTON_WHEELUP then DocumentUI.Scroll(-1) else DocumentUI.Scroll(1);
    end
    else if DocumentUI.Region('search-rows', View) and DocumentUI.Region('search-row-measure', Measure) and (Measure.H > 0) then
    begin
      Range := Max(0, Length(fRows) * Measure.H - View.H);
      Position := DocumentUI.ScrollPosition('search-rows');
      if Range > 0 then
      begin
        Step := Measure.H / Range;
        if MouseButton = SDL_BUTTON_WHEELUP then Position := Max(0, Position - Step)
        else Position := Min(1, Position + Step);
        DocumentUI.ScrollTo('search-rows', Position);
      end;
      First := Floor(Position * Range / Measure.H + 0.01);
      Capacity := Max(1, Floor(View.H / Measure.H + 0.01));
      fFocus := EnsureRange(fFocus, First, Min(High(fRows), First + Capacity - 1));
      fDocumentFocus := -999;
    end;
    Exit;
  end;
  Action := DocumentUI.TakeAction; Target := DocumentUI.ActionTarget;
  if Action = '' then Exit;
  if (Action = uiSearchRow) or (Action = uiSearchCategoryPrevious) or (Action = uiSearchCategoryNext) or
      (Action = uiSearchRemove) then
  begin
    if not TryStrToInt(Target, Index) or (Index < 0) or (Index >= Length(fRows)) then Exit;
    fFocus := Index;
    RefreshRows;
    if Action = uiSearchCategoryPrevious then ParseInput(SDLK_LEFT, 0, true)
    else if Action = uiSearchCategoryNext then ParseInput(SDLK_RIGHT, 0, true)
    else if Action = uiSearchRemove then RemoveRow(Index);
  end
  else if Action = uiSearchSuggestion then
  begin
    if not TryStrToInt(Target, Index) or (Index < 0) or (Index >= Length(fMatches)) then Exit;
    fSuggestionIndex := Index;
    AcceptSuggestion;
  end
  else if Action = uiSearchAdd then AddRow
  else if Action = uiSearchClose then ActivateAction(2)
  else if Action = uiSearchPresets then begin fFocus := Length(fRows); ActivateAction(0); end
  else if Action = uiSearchClear then begin fFocus := Length(fRows) + 1; ActivateAction(1); end
  else if Action = uiSearchLock then begin fFocus := Length(fRows) + 3; ActivateAction(3); end;
end;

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
  SetLength(fRows, 1);
  fPlaylist := -1;
  fDocumentFocus := -999;
  fDocumentSuggestion := -1;
  fDocumentFirst := -1; fDocumentCount := -1;
  fDocumentSuggestionKey := #1;
  DocumentUI := TDocumentUI.Open(uiSongSearchRole, 'search.rows');
  if DocumentUI <> nil then begin fDocumentDirty := true; fDocumentReveal := true; Exit; end;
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
  DocumentUI.Free;
  for Kind := Low(TSongFilter) to High(TSongFilter) do
  begin fValueCache[Kind].Values.Free; fValueCache[Kind].Keys.Free; end;
  fSuggestions.Free;
  fLockIcons.Free;
  fFooter.Free;
  inherited;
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
    if (fTypingRow < 0) or (Trim(fRows[fTypingRow].Query) <> '') then
    begin
      fTypingRow := Length(fRows);
      SetLength(fRows, fTypingRow + 1);
    end;
    fRows[fTypingRow].Kind := fltAll;
  end;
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

function TScreenSongJumpto.FilterSummary: UTF8String;
var R: integer;
begin
  Result := '';
  for R := 0 to High(fRows) do
    if Trim(fRows[R].Query) <> '' then
    begin
      if Result <> '' then Result := Result + ' / ';
      Result := Result + CategoryCaption(fRows[R].Kind) + ': ' + fRows[R].Query;
    end;
end;

procedure TScreenSongJumpto.RefreshRows;
var S, R, I, Delta: integer; OffsetY: real;
begin
  if DocumentUI <> nil then
  begin
    fDocumentDirty := true; fDocumentReveal := true;
    Exit;
  end;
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
  fPending := true;
  fChangedTick := SDL_GetTicks;
  fSuggestionFocus := false;
  RefreshRows;
end;

procedure TScreenSongJumpto.UpdateFilter;
begin
  if fPending and (SDL_GetTicks - fChangedTick >= SEARCH_DEBOUNCE_MS) then FlushChanges;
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
  if Trim(fRows[High(fRows)].Query) <> '' then SetLength(fRows, Length(fRows) + 1);
  fFocus := High(fRows);
  RefreshRows;
end;

procedure TScreenSongJumpto.RemoveRow(Index: integer);
var R: integer;
begin
  if Length(fRows) = 1 then fRows[0].Query := ''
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
    2: Visible := false;
    3: begin FlushChanges; ToggleLibraryLockdown; fSuggestionContext := #1; end;
  end;
end;

procedure TScreenSongJumpto.MoveFocus(Direction: integer);
begin
  fFocus := (fFocus + Direction + Length(fRows) + 4) mod (Length(fRows) + 4);
  if fFocus = Length(fRows) + 2 then Inc(fFocus, Direction);
  if fFocus = Length(fRows) + 2 then Inc(fFocus, Direction);
  RefreshRows;
end;

function TScreenSongJumpto.ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean = false): boolean;
var S: integer;
begin
  Result := true;
  if not PressedDown then Exit;
  if (PressedKey = SDLK_SPACE) and (SDL_GetModState and KMOD_CTRL <> 0) then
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
  if SDL_GetModState and KMOD_ALT <> 0 then
  begin
    case PressedKey of
      SDLK_c: begin ActivateAction(1); Exit; end;
      SDLK_l: begin fLockShortcutPending := true; Exit; end;
    end;
    Exit;
  end;
  if (fFocus < Length(fRows)) and (IsAlphaNumericChar(CharCode) or
    IsPunctuationChar(CharCode) or (CharCode = 32)) then
  begin
    fRows[fFocus].Query := fRows[fFocus].Query + UCS4ToUTF8String(CharCode);
    Changed;
    Exit;
  end;
  case PressedKey of
    SDLK_F1: ScreenPopupHelp.ShowPopup;
    SDLK_TAB:
      if SDL_GetModState and KMOD_SHIFT <> 0 then MoveFocus(-1) else MoveFocus(1);
    SDLK_ESCAPE: begin Visible := false; AudioPlayback.PlaySound(SoundLib.Back); end;
    SDLK_RETURN: if fFocus < Length(fRows) then Visible := false
                 else ActivateAction(fFocus - Length(fRows));
    SDLK_SPACE: if fFocus >= Length(fRows) then ActivateAction(fFocus - Length(fRows));
    SDLK_BACKSPACE:
      if fFocus < Length(fRows) then
      begin
        if fRows[fFocus].Query = '' then RemoveRow(fFocus)
        else
        begin
          S := fFocus - fFirst;
          if DocumentUI <> nil then UTF8Delete(fRows[fFocus].Query, LengthUTF8(fRows[fFocus].Query), 1)
          else
          begin
            Button[fInputs[S]].Text[0].DeleteLastLetter;
            fRows[fFocus].Query := Button[fInputs[S]].Text[0].Text;
          end;
          Changed;
        end;
      end;
    SDLK_DOWN:
      if not Repeated then
      begin
        if (fFocus = High(fRows)) and (Trim(fRows[fFocus].Query) <> '') then AddRow
        else MoveFocus(1);
      end;
    SDLK_UP: MoveFocus(-1);
    SDLK_INSERT: AddRow;
    SDLK_LEFT, SDLK_RIGHT:
      if fFocus < Length(fRows) then
      begin
        S := Ord(fRows[fFocus].Kind);
        if PressedKey = SDLK_LEFT then S := (S + Ord(High(TSongFilter))) mod (Ord(High(TSongFilter)) + 1)
        else S := (S + 1) mod (Ord(High(TSongFilter)) + 1);
        if (S = Ord(fltFolder)) and (Ini.FolderFiltering = 0) then
          if PressedKey = SDLK_LEFT then S := Ord(fltAge) else S := Ord(fltAll);
        fRows[fFocus].Kind := TSongFilter(S);
        Changed;
        FlushChanges;
      end
      else if PressedKey = SDLK_LEFT then MoveFocus(-1) else MoveFocus(1);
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
  if DocumentUI <> nil then Exit(ParseDocumentMouse(MouseButton, BtnDown, X, Y));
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
    ApplyFilter;
end;

function TScreenSongJumpto.ApplyFilter: cardinal;
var I: integer; Active: boolean;
begin
  Active := false;
  for I := 0 to High(fRows) do Active := Active or (Trim(fRows[I].Query) <> '');
  if fPlaylistSearch and (PlaylistMan.CurPlayList = fPlaylist) then
  begin
    PlaylistMan.SetPlayList(fPlaylist, fLastPlayed);
    if not Active then Exit(CatSongs.VisibleSongs);
  end;
  Result := CatSongs.SetFilters(fRows);
  if fPlaylistSearch and (PlaylistMan.CurPlayList = fPlaylist) then
  begin
    Result := 0;
    for I := 0 to High(CatSongs.Song) do
    begin
      if CatSongs.Song[I].Visible and (PlaylistMan.GetIndexbySongID(I) = -1) then
        CatSongs.Song[I].Visible := false;
      if CatSongs.Song[I].Visible then Inc(Result);
    end;
    CatSongs.ResetVisibleIndexCache;
  end;
end;

procedure TScreenSongJumpto.SetVisible(Value: boolean);
begin
  if not Value then FlushChanges;
  if not fVisible and Value then OnShow;
  SetTextInput(Value or ((Ini.SongKeyboard = 0) and ScreenSong.FreeListMode));
  fVisible := Value;
end;

procedure TScreenSongJumpto.ResetFilters;
begin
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
  if DocumentUI = nil then inherited;
  fDocumentDirty := true; fDocumentReveal := true;
  fDocumentSuggestionKey := #1; fDocumentFirst := -1; fDocumentCount := -1;
  fDocumentFocus := -999; fDocumentSuggestion := -1;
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
  if DocumentUI = nil then Theme.SongJumpto.IType[9] := Language.Translate('SONG_JUMPTO_TYPE10') + ' (' + Country + ')';
  if (CatSongs.CatNumShow <> -2) and not fPending then
  begin
    ResetFilters;
    fPlaylistSearch := (CatSongs.CatNumShow = -3) and (PlaylistMan.CurPlayList <> -1);
    fPlaylist := PlaylistMan.CurPlayList;
    if DocumentUI <> nil then fDocumentFound := Format(Language.Translate('SONG_JUMPTO_SONGSFOUND'), [CatSongs.VisibleSongs])
    else Text[0].Text := Format(Theme.SongJumpto.SongsFound, [CatSongs.VisibleSongs]);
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
  if fLockShortcutPending and (SDL_GetModState and KMOD_ALT = 0) then
  begin
    fLockShortcutPending := false;
    FlushChanges;
    ToggleLibraryLockdown;
    fSuggestionContext := #1;
  end;
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  if DocumentUI <> nil then begin SyncDocument; Exit(DocumentUI.Draw(false, true)); end;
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
  if (fFocus >= Length(fRows)) or (fRows[fFocus].Kind = fltAll) then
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
      Mask := CatSongs.FilterMask(fRows, fFocus);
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
  Query := Copy(Query, FilterTermStart(Query, Kind = fltYear, Kind = fltFolder), MaxInt);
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
    SuggestionPrefix + fValues[fMatches[fSuggestionIndex]], fRows[fFocus].Kind = fltYear, fRows[fFocus].Kind = fltFolder);
  Changed;
  FlushChanges;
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
  if DocumentUI <> nil then
  begin
    if Count = 0 then fDocumentFound := Language.Translate('SONG_JUMPTO_NOSONGSFOUND')
    else fDocumentFound := Format(Language.Translate('SONG_JUMPTO_SONGSFOUND'), [Count]);
  end
  else if Count = 0 then Text[0].Text := Theme.SongJumpto.NoSongsFound
  else Text[0].Text := Format(Theme.SongJumpto.SongsFound, [Count]);

  if FilterSummary = '' then
    ScreenSong.HideCatTL
  else
    if DocumentUI <> nil then ScreenSong.ShowCatTLCustom(Format(Language.Translate('SONG_JUMPTO_CATTEXT'), [FilterSummary]))
    else ScreenSong.ShowCatTLCustom(Format(Theme.SongJumpto.CatText, [FilterSummary]));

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
