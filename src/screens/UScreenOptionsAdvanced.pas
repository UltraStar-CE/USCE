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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/screens/UScreenOptionsAdvanced.pas $
 * $Id: UScreenOptionsAdvanced.pas 2338 2010-05-03 21:58:30Z k-m_schindler $
 *}

unit UScreenOptionsAdvanced;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

{$IFDEF DARWIN}
  {$modeswitch objectivec1}
{$ENDIF}

uses
  UDisplay, UPath,
  UFiles,
  UIni,
  UMenu, UMenuSelectSlide,
  UMusic,
  UPartyOptions,
  UThemes,
  sdl2;

type
  TSyncerFolderReason = (sfEnable, sfManual, sfDownload);
  TScreenOptionsAdvanced = class(TOptionsMenu)
    private
      PartyPage, RandomPage: boolean;
      RandomMenu: TScreenOptionsAdvanced;
      PartyButton, JokerCountSlide: integer;
      SyncerPortButton, SyncerFolderButton: integer;
      SyncerFolder, DeclinedSyncerFolder: IPath;
      Schema: TPartyModeOptions;
      Settings, Indices, Slides: TPartyOptionValues;
      ShowInSetup: array of boolean;
      Eyes: TVisibilityIcons;
      procedure LoadPartyWidgets;
      procedure SaveAndReturn;
      procedure UpdatePartyValue;
    public
      procedure UpdateSyncerPort;
      procedure OfferSyncerFolder(Reason: TSyncerFolderReason);
      constructor Create; override;
      constructor CreateParty(ForRandomRounds: boolean = false);
      destructor Destroy; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
    private
      EditorPathButton: integer;
    protected
      procedure LoadWidgets; override;
      procedure LoadLegend; override;
  end;

const
  ID='ID_078';   //for help system

implementation

uses
  UGraphic, UExternalSongTools, URenderer, UScale, Math, UMenuList, UText,
  UParty, UPartyConfiguredRules,
  UHelp,
  ULanguage,
  ULog,
  UUnicodeUtils,
  SysUtils, USyncerWeb, USongs, UFilesystem, ULibraryLockdown
  {$IF Defined(WINDOWS)}, Windows, CommDlg
  {$ELSEIF Defined(DARWIN)}, CocoaAll
  {$ELSEIF Defined(UNIX)}, BaseUnix, Process
  {$ENDIF};

type
  InteractionID = (
    iScreenFadeSlide,
    iEffectSingSlide,
    iOnSongClickSlide,
    iAskBeforeDelSlide,
    iPartyPopupSlide,
    iSingScoresSlide,
    iDuetScoresSlide,
    iTopScoresSlide,
    iBackButton
  );

procedure SyncerFolderConfirmed(Value: boolean; Data: Pointer);
var
  Options: TScreenOptionsAdvanced;
  Folder: IPath;
begin
  Options := TScreenOptionsAdvanced(Data);
  Folder := Options.SyncerFolder;
  Options.SyncerFolder := nil;
  if not Value then
  begin
    Options.DeclinedSyncerFolder := Folder;
    Exit;
  end;
  if LibraryLockdown.Active then Exit;
  if Ini.AddSongDirectory(Folder) and not Songs.RequestRefresh(Folder) then
    Songs.LoadSongList;
end;

procedure TScreenOptionsAdvanced.OfferSyncerFolder(Reason: TSyncerFolderReason);
var
  Folder: IPath;
  DisplayPath: UTF8String;
  N: integer;
begin
  if LibraryLockdown.Active then Exit;
  Folder := TSyncerClient.SongFolder;
  if not Folder.IsSet then
  begin
    if Reason = sfManual then ScreenPopupInfo.ShowPopup(Language.Translate('SYNCER_FOLDER_UNKNOWN'));
    Exit;
  end;
  if Ini.HasSongDirectory(Folder) then
  begin
    if Reason = sfManual then ScreenPopupInfo.ShowPopup(Language.Translate('SYNCER_FOLDER_INCLUDED'));
    Exit;
  end;
  // Respect a refusal for this folder while still noticing a new download location.
  if (Reason = sfDownload) and Assigned(DeclinedSyncerFolder) and
     Folder.Equals(DeclinedSyncerFolder, not FileSystem.IsCaseSensitive) then Exit;
  SyncerFolder := Folder;
  // The popup wraps at spaces and treats a backslash followed by n as a line break.
  DisplayPath := StringReplace(Folder.ToUTF8, PathDelim, '/', [rfReplaceAll]);
  with ScreenPopupCheck.Text[0] do
  begin
    N := LengthUTF8(DisplayPath);
    while (W > 0) and (N > 1) and
      (MeasureTextMaxLineWidth(DisplayPath, ResolveThemeFont(FontFile, Font), Style, Size) > W) do
    begin
      N := Math.Min(N - 1, 100);
      DisplayPath := '...' + UTF8Copy(DisplayPath, LengthUTF8(DisplayPath) - N + 1);
    end;
  end;
  ScreenPopupCheck.ShowPopup(Format(Language.Translate('SYNCER_CONFIRM_FOLDER'), [DisplayPath]),
    @SyncerFolderConfirmed, Self);
end;

procedure TScreenOptionsAdvanced.UpdateSyncerPort;
var Value: UTF8String;
begin
  if Ini.SyncerPort = 0 then Value := 'Auto' else Value := IntToStr(Ini.SyncerPort);
  Button[SyncerPortButton].Text[0].Text := Language.Translate('SYNCER_PORT') + ' - ' + Value;
end;

procedure SyncerPortEntered(Value: boolean; Data: Pointer);
var Port: integer;
begin
  if not Value or (Trim(ScreenPopupInsertUser.Username) = '') then Exit;
  Port := StrToIntDef(Trim(ScreenPopupInsertUser.Username), -1);
  if (Port < 0) or (Port > 65535) then
  begin
    ScreenPopupError.ShowPopup(Language.Translate('SYNCER_INVALID_PORT'));
    Exit;
  end;
  Ini.SyncerPort := Port;
  ScreenOptionsAdvanced.UpdateSyncerPort;
end;

{$IF Defined(WINDOWS)}
type PEditorFilename = ^TOpenFilenameW;

function ChooseEditorFile(Dialog: PEditorFilename): BOOL; stdcall;
  external 'comdlg32.dll' name 'GetOpenFileNameW';

function PickEditorFile(out Selected: UTF8String): boolean;
var
  Dialog: TOpenFilenameW;
  Filename: array[0..32767] of WideChar;
  CurrentPath: UnicodeString;
begin
  FillChar(Dialog, SizeOf(Dialog), 0);
  FillChar(Filename, SizeOf(Filename), 0);
  CurrentPath := Copy(UTF8Decode(Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor]), 1, High(Filename));
  if CurrentPath <> '' then
    Move(CurrentPath[1], Filename[0], Length(CurrentPath) * SizeOf(WideChar));
  Dialog.lStructSize := SizeOf(Dialog);
  Dialog.hwndOwner := GetActiveWindow;
  Dialog.lpstrFilter := 'Applications (*.exe)'#0'*.exe'#0#0;
  Dialog.lpstrFile := @Filename[0];
  Dialog.nMaxFile := Length(Filename);
  Dialog.Flags := OFN_FILEMUSTEXIST or OFN_PATHMUSTEXIST or OFN_NOCHANGEDIR;
  Result := ChooseEditorFile(@Dialog);
  if Result then
    Selected := UTF8Encode(UnicodeString(PWideChar(@Filename[0])));
end;
{$ELSEIF Defined(DARWIN)}
function PickEditorFile(out Selected: UTF8String): boolean;
var
  Panel: NSOpenPanel;
  SelectedURL, ExecutableURL: NSURL;
  Bundle: NSBundle;
  Folder: UTF8String;
begin
  Result := false;
  Panel := NSOpenPanel.openPanel;
  Panel.setTitle(NSString.stringWithUTF8String(PChar(Language.Translate('EXTERNAL_SONG_EDITOR_PATH'))));
  Panel.setCanChooseFiles(true);
  Panel.setCanChooseDirectories(false);
  Panel.setTreatsFilePackagesAsDirectories(false);
  Panel.setAllowsMultipleSelection(false);
  if Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor] <> '' then
  begin
    Folder := Path(Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor]).GetParent.ToUTF8;
    if SameText(ExtractFileName(ExcludeTrailingPathDelimiter(Folder)), 'MacOS') then
    begin
      Folder := Path(Folder).GetParent.GetParent.ToUTF8;
      if SameText(ExtractFileExt(ExcludeTrailingPathDelimiter(Folder)), '.app') then
        Folder := Path(Folder).GetParent.ToUTF8
      else
        Folder := Path(Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor]).GetParent.ToUTF8;
    end;
    Panel.setDirectoryURL(NSURL.fileURLWithPath_isDirectory(NSString.stringWithUTF8String(PChar(Folder)), true));
  end;
  if Panel.runModal <> NSModalResponseOK then Exit;

  SelectedURL := Panel.URL;
  if SelectedURL = nil then Exit;
  Selected := UTF8String(SelectedURL.fileSystemRepresentation);
  if LowerCase(ExtractFileExt(ExcludeTrailingPathDelimiter(Selected))) = '.app' then
  begin
    Bundle := NSBundle.bundleWithURL(SelectedURL);
    if Bundle = nil then Exit;
    ExecutableURL := Bundle.executableURL;
    if ExecutableURL = nil then Exit;
    Selected := UTF8String(ExecutableURL.fileSystemRepresentation);
  end;
  Result := true;
end;
{$ELSEIF Defined(UNIX)}
function FindEditorPicker(KDE: boolean): string;
begin
  if KDE then
    Result := FileSearch('kdialog', GetEnvironmentVariable('PATH'), false)
  else
    Result := FileSearch('zenity', GetEnvironmentVariable('PATH'), false);
  if (Result = '') or not Path(Result).IsAbsolute or (fpAccess(PChar(Result), X_OK) <> 0) then
    Result := '';
end;

function PickEditorFile(const Picker: string; KDE: boolean; out Selected: UTF8String): boolean;
var
  Title, StartPath, Output: string;
begin
  Title := Language.Translate('EXTERNAL_SONG_EDITOR_PATH');
  StartPath := Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor];
  if StartPath = '' then StartPath := IncludeTrailingPathDelimiter(GetUserDir);
  if KDE then
    Result := RunCommand(Picker, ['--title', Title, '--getopenfilename', StartPath], Output, [poRunIdle])
  else
    Result := RunCommand(Picker, ['--title=' + Title, '--file-selection', '--filename=' + StartPath], Output, [poRunIdle]);
  if not Result then Exit;
  // The helpers append a newline to the selected path.
  if (Output <> '') and (Output[Length(Output)] = #10) then
    SetLength(Output, Length(Output) - 1);
  Selected := Output;
  Result := true;
end;
{$ENDIF}

procedure SetEditorPath(const Selected: UTF8String);
begin
  if not IsEditorExecutable(Path(UTF8Decode(Selected))) then
  begin
    ScreenPopupError.ShowPopup(Language.Translate('EXTERNAL_SONG_LAUNCH_ERROR'));
    Exit;
  end;
  Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor] := Selected;
end;

{$IF Defined(UNIX) and not Defined(DARWIN)}
procedure ExternalToolPathEntered(Value: boolean; Data: Pointer);
begin
  if not Value then Exit;
  SetEditorPath(Trim(ScreenPopupInsertUser.Username));
end;

{$ENDIF}

procedure BrowseSongEditor;
var
  Selected: UTF8String;
  {$IF Defined(UNIX) and not Defined(DARWIN)}
  KDE: boolean;
  Picker: string;
  {$ENDIF}
begin
  {$IF Defined(WINDOWS) or Defined(DARWIN)}
  if not PickEditorFile(Selected) then Exit;
  {$ELSEIF Defined(UNIX)}
  KDE := Pos(':KDE:', ':' + UpperCase(GetEnvironmentVariable('XDG_CURRENT_DESKTOP')) + ':') > 0;
  Picker := FindEditorPicker(KDE);
  if Picker = '' then
  begin
    KDE := not KDE;
    Picker := FindEditorPicker(KDE);
  end;
  if Picker = '' then
  begin
    ScreenPopupInsertUser.ShowTextPrompt(Language.Translate('EXTERNAL_SONG_EDITOR_PATH'),
      'EXTERNAL_SONG_PATH_HINT', Language.Translate('FILTER_PRESET_SAVE'),
      @ExternalToolPathEntered, nil, Ini.ExternalSongEditorPaths[Ini.ExternalSongEditor], 'EXTERNAL_SONG_PATH');
    Exit;
  end;
  try
    if not PickEditorFile(Picker, KDE, Selected) then Exit;
  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'External song editor picker');
      Exit;
    end;
  end;
  {$ELSE}
  Exit;
  {$ENDIF}
  SetEditorPath(Selected);
end;

function TScreenOptionsAdvanced.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var WasEnabled: boolean;
begin
  Result := true;
  if (PressedDown) then
  begin // Key Down
    // check normal keys
    case PressedKey of
      SDLK_Q:
        begin
          Result := false;
          Exit;
        end;
    end;

    if (Interactions[SelInteraction].Typ = iSelectS) and
       (Interactions[SelInteraction].Num = JokerCountSlide) then
      case PressedKey of
        SDLK_PLUS, SDLK_EQUALS, SDLK_KP_PLUS: PressedKey := SDLK_RIGHT;
        SDLK_MINUS, SDLK_KP_MINUS: PressedKey := SDLK_LEFT;
      end;

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE :
        begin
          SaveAndReturn;
        end;
      SDLK_V:
        if PartyPage and not Repeated and (Interactions[SelInteraction].Typ = iSelectS) then
          SelectsS[Interactions[SelInteraction].Num].ToggleVisibility;
      SDLK_TAB:
      begin
        ScreenPopupHelp.ShowPopup();
      end;
      SDLK_RETURN:
        begin
          if Interactions[SelInteraction].Typ = iButton then
          begin
            if not PartyPage and (Interactions[SelInteraction].Num = EditorPathButton) then
            begin
              if Ini.ExternalSongEditor <> 0 then
                BrowseSongEditor
              else
                ScreenPopupError.ShowPopup(Language.Translate('EXTERNAL_SONG_DISABLED'));
              Exit;
            end;
            if not PartyPage and (Interactions[SelInteraction].Num = SyncerPortButton) then
            begin
              ScreenPopupInsertUser.ShowTextPrompt(
                Language.Translate('SYNCER_CURRENT_PORT'),
                'SYNCER_PORT_HINT', Language.Translate('FILTER_PRESET_SAVE'),
                @SyncerPortEntered, nil, '', 'SYNCER_PORT');
              Exit;
            end;
            if not PartyPage and (Interactions[SelInteraction].Num = SyncerFolderButton) then
            begin
              OfferSyncerFolder(sfManual);
              Exit;
            end;
            if not PartyPage and (Interactions[SelInteraction].Num = PartyButton) then
            begin
              FreeAndNil(ScreenOptionsParty);
              ScreenOptionsParty := TScreenOptionsAdvanced.CreateParty;
              FadeTo(@ScreenOptionsParty);
            end
            else if Assigned(RandomMenu) and (Interactions[SelInteraction].Num = PartyButton) then
              FadeTo(@RandomMenu, SoundLib.Start)
            else SaveAndReturn;
          end;
        end;
      SDLK_DOWN:
        InteractNext;
      SDLK_UP :
        InteractPrev;
      SDLK_LEFT, SDLK_RIGHT:
        if Interactions[SelInteraction].Typ = iSelectS then
        begin
          WasEnabled := Ini.ExternalSongSearch <> 0;
          AudioPlayback.PlaySound(SoundLib.Option);
          if PressedKey = SDLK_RIGHT then InteractInc else InteractDec;
          if RandomPage then UpdatePartyValue;
          if not PartyPage and not WasEnabled and (Ini.ExternalSongSearch <> 0) then
            OfferSyncerFolder(sfEnable);
        end;
    end;
  end;
end;

constructor TScreenOptionsAdvanced.Create;
begin
  inherited Create;
  JokerCountSlide := -1;
  Description := Language.Translate('SING_OPTIONS_ADVANCED_DESC');
  WhereAmI := Language.Translate('SING_OPTIONS_ADVANCED_WHEREAMI');
  Load;
  Interaction := 0;
end;

// One pair of smooth, tintable icons for all the rows in this menu.
function SetupEye(Shown: boolean): TTexture;
const Size = 64;
var
  Pixels: array[0..Size * Size * 4 - 1] of byte;
  I, J: integer;
  X, Y, D, Slash, Along: double;
begin
  FillChar(Pixels, SizeOf(Pixels), 255);
  for J := 0 to Size - 1 do
    for I := 0 to Size - 1 do
    begin
      X := (I + 0.5) * 24 / Size - 12;
      Y := (J + 0.5) * 24 / Size - 12;
      D := Math.Min(Abs(Hypot(X, Abs(Y) + 4.5) - 11.5) - 1, Hypot(X, Y) - 3.2);
      if not Shown then
      begin
        Along := EnsureRange((X + Y) / 2, -9.0, 9.0);
        Slash := Hypot(X - Along, Y - Along);
        D := Math.Min(Slash - 1, Math.Max(D, 2.6 - Slash));
      end;
      Pixels[(J * Size + I) * 4 + 3] := Round(255 * EnsureRange(0.5 - D * Size / 24, 0.0, 1.0));
    end;
  Result := Renderer.CreateTexture(PChar(@Pixels[0]), nil, Size, Size, TEXTURE_TYPE_TRANSPARENT);
  if Result <> nil then Result.ScaleMode := lsUniform;
end;

destructor TScreenOptionsAdvanced.Destroy;
begin
  RandomMenu.Free;
  Eyes[false].Free;
  Eyes[true].Free;
  inherited;
end;

constructor TScreenOptionsAdvanced.CreateParty(ForRandomRounds: boolean);
begin
  inherited Create;
  PartyPage := true;
  Eyes[false] := SetupEye(false);
  Eyes[true] := SetupEye(true);
  JokerCountSlide := -1;
  RandomPage := ForRandomRounds;
  if RandomPage then
    Description := Language.Translate('PARTY_ALL_RANDOM')
  else
  begin
    Description := Language.Translate('PARTY_SETUP_DEFAULTS');
    // Keep the child alive until leaving Party so Back never saves a partial edit.
    RandomMenu := TScreenOptionsAdvanced.CreateParty(true);
  end;
  WhereAmI := Language.Translate('PARTY_MODE');
  Load;
end;

procedure TScreenOptionsAdvanced.LoadLegend;
var
  Cap: TThemeStatic;
  Caption: TThemeText;
begin
  inherited;
  if not PartyPage or (Length(Theme.OptionsSub.LegendStatic) = 0) or
     (Length(Theme.OptionsSub.LegendText) = 0) then Exit;
  Cap := Theme.OptionsSub.LegendStatic[High(Theme.OptionsSub.LegendStatic)];
  Caption := Theme.OptionsSub.LegendText[High(Theme.OptionsSub.LegendText)];
  Cap.X := Caption.X + Theme.OptionsSub.SetupLegendOffset;
  Cap.KeyCap := 'V';
  Caption.X := Cap.X + Cap.W + Theme.OptionsSub.SetupLegendGap;
  Caption.Text := Language.Translate('PARTY_SETUP_VISIBILITY');
  AddStatic(Cap);
  Text[AddText(Caption)].SingleLineWidth := Math.Max(1, RenderW - Theme.OptionsSub.GridPadding - Caption.X);
end;

procedure TScreenOptionsAdvanced.LoadPartyWidgets;
type
  TSection = (psEffects, psScores, psLength, psTeams, psPlayback, psQuiz, psAudience, psOther);
const
  Titles: array[TSection] of UTF8String = (
    'PARTY_GRID_EFFECTS', 'PARTY_GRID_SCORES', 'PARTY_GRID_LENGTH', 'PARTY_GRID_TEAMS',
    'PARTY_GRID_PLAYBACK', 'MODE_GUESSSONG_NAME', 'PARTY_GRID_AUDIENCE', 'PARTY_GRID_OTHER');
var
  I, GroupStart: integer;
  Section: TSection;
  Started: boolean;
  Sections: array of TSection;

  function SectionOf(Index: integer): TSection;
  begin
    with Schema[Index] do
    begin
      if (CoverageFor <> '') or ((Index < High(Schema)) and
         (Schema[Index + 1].CoverageFor = Key)) then Exit(psEffects);
      if (ActivityKey = 'guess_song') or (Key = 'guess_song') then Exit(psQuiz);
      if (Key = 'audience_choice') or (Key = 'rapid_tap') or
         (Key = 'spectator_challenge') then Exit(psAudience);
      if (Key = 'min_target') or (Key = 'max_target') or (Key = 'hold_the_line') or
         (Key = 'perfect_lines') or (Key = 'personal_performance') then Exit(psScores);
      if (Key = 'team_voices') or (Key = 'shared_lines') or (Key = 'handicap') or
         (Key = 'choir') then Exit(psTeams);
      if (Key = 'short_song') or (Key = 'pass_mic') or (Key = 'pass_medley') or (Key = 'medley_songs') or
         (Key = 'micro_seconds') then Exit(psLength);
      if (Key = 'cues') or (Key = 'blind_lead') or (Key = 'speed_changes') or
         (Key = 'speed_highscores') or (Key = 'key_change') then Exit(psPlayback);
      Result := psOther;
    end;
  end;

  procedure BindSetup(Index: integer; const Key: UTF8String);
  begin
    ShowInSetup[Index] := Ini.PartyCanEdit(Key);
    SelectsS[High(SelectsS)].BindVisibility(ShowInSetup[Index], Eyes);
  end;

  procedure AddRule(I: integer);
  var
    J: integer;
    Caption, GroupKey: UTF8String;
    Labels: TPartyOptionLabels;
  begin
    Indices[I] := PartyOptionIndex(Schema[I], Settings[I]);
    SetLength(Labels, Length(Schema[I].Values));
    for J := 0 to High(Labels) do
    begin
      Labels[J] := IntToStr(Schema[I].Values[J]);
      if (Schema[I].CoverageFor <> '') or
         ((I < High(Schema)) and (Schema[I + 1].CoverageFor <> '')) then
        Labels[J] := Labels[J] + '%';
      if (J < Length(Schema[I].ValueLabels)) and (Schema[I].ValueLabels[J] <> '') then
        Labels[J] := Language.Translate(Schema[I].ValueLabels[J]);
    end;
    Caption := Schema[I].LabelText;
    if (I < High(Schema)) and (Schema[I + 1].CoverageFor = Schema[I].Key) then
      Caption := Caption + '_CHANCE';
    if Schema[I].Key = 'guess_song' then Caption := 'PARTY_GRID_INCLUDE_QUIZ';
    Slides[I] := AddSelectSlide(Caption, Indices[I], Labels);
    GroupKey := PartyOptionGroup(Schema, I);
    if (I = 0) or (GroupKey <> PartyOptionGroup(Schema, I - 1)) then
    begin
      GroupStart := I;
      BindSetup(I, GroupKey);
    end
    else SelectsS[Slides[I]].BindVisibility(ShowInSetup[GroupStart], Eyes);
  end;
begin
  AllowGrid := true;
  if not RandomPage then
  begin
    SetLength(ShowInSetup, 2);
    AddSelectSlide('SING_OPTIONS_ADVANCED_PARTYPOPUP', Ini.PartyPopup, IPartyPopupTranslated);
    JokerCountSlide := AddSelectSlide('PARTY_JOKERS', Ini.PartyJokers, CreateNumericOptionArray(0, MaxPartyJokers));
    AddSelectSlide('PARTY_JOKER_CHOICE', Ini.PartyJokerChoice,
      [Language.Translate('PARTY_JOKER_RANDOM'), Language.Translate('PARTY_JOKER_CHOOSE')]);
    AddSelectSlide('PARTY_JOKER_COST', Ini.PartyJokerCost,
      [Language.Translate('PARTY_JOKER_ALWAYS'), Language.Translate('PARTY_JOKER_SCORED')]);
    AddSelectSlide('PARTY_HIGHSCORES', Ini.PartyHighscores, IPartyHighscoresTranslated);
    BindSetup(0, 'individual_highscores');
    AddSelectSlide('PARTY_OPTION_AUDIENCE_REACTIONS', Ini.PartyReactions,
      [Language.Translate('OPTION_VALUE_OFF'), Language.Translate('OPTION_VALUE_ON')]);
    BindSetup(1, 'audience_reactions');
    PartyButton := AddSubmenu('PARTY_ALL_RANDOM');
    Exit;
  end;

  Schema := RandomPartySchema(Party.FormationOptions);
  Settings := Ini.LoadPartyRandomOptions(Schema);
  SetLength(Indices, Length(Schema));
  SetLength(Slides, Length(Schema));
  SetLength(ShowInSetup, Length(Schema));
  // Keep the schema and saved values in their original order. Only the
  // controls move. Every option, including new ones, gets exactly one row.
  SetLength(Sections, Length(Schema));
  for I := 0 to High(Schema) do Sections[I] := SectionOf(I);
  GroupStart := 0;
  for Section := Low(TSection) to High(TSection) do
  begin
    if Section = psScores then FirstColumnStart := Length(Widgets);
    if Section = psPlayback then SecondColumnStart := Length(Widgets);
    Started := false;
    for I := 0 to High(Schema) do
    begin
      if Sections[I] <> Section then Continue;
      if not Started then
      begin
        AddSection(Titles[Section]);
        Started := true;
      end;
      AddRule(I);
    end;
  end;
end;

procedure TScreenOptionsAdvanced.UpdatePartyValue;
var I, J: integer;
begin
  for I := 0 to High(Schema) do
    if Slides[I] = Interactions[SelInteraction].Num then
    begin
      SetPartyOptionValue(Schema, Settings, I, Schema[I].Values[Indices[I]]);
      for J := 0 to High(Schema) do
      begin
        Indices[J] := PartyOptionIndex(Schema[J], Settings[J]);
        SelectsS[Slides[J]].SelectedOption := Indices[J];
      end;
      Exit;
    end;
end;

procedure TScreenOptionsAdvanced.SaveAndReturn;
var I: integer;
  procedure SaveEditable(Enabled: boolean; const Key: UTF8String);
  begin
    if not Enabled then Exit;
    if Ini.PartyEditable <> '' then Ini.PartyEditable := Ini.PartyEditable + ',';
    Ini.PartyEditable := Ini.PartyEditable + Key;
  end;
begin
  AudioPlayback.PlaySound(SoundLib.Back);
  if RandomPage then
  begin
    FadeTo(@ScreenOptionsParty);
    Exit;
  end;
  if PartyPage then
  begin
    Ini.PartyEditable := '';
    SaveEditable(ShowInSetup[0], 'individual_highscores');
    SaveEditable(ShowInSetup[1], 'audience_reactions');
    for I := 0 to High(RandomMenu.Schema) do
      SaveEditable(RandomMenu.ShowInSetup[I], PartyOptionGroup(RandomMenu.Schema, I));
    Ini.SavePartyRandomOptions(RandomMenu.Schema, RandomMenu.Settings);
    FadeTo(@ScreenOptionsAdvanced);
  end
  else FadeTo(@ScreenOptions);
  Ini.Save;
end;

procedure TScreenOptionsAdvanced.OnShow;
begin
  inherited;

  if not PartyPage then Interaction := 0
  else if Scrollable and InteractionIsScrollable then UpdateScrollPosition;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenOptionsAdvanced');
end;

procedure TScreenOptionsAdvanced.LoadWidgets;
var
  NoteType: TNoteType;
  Weight: integer;
  DefaultSuffix: UTF8String;
  WeightOptions: array[0..MaxScoreFactor] of UTF8String;
begin
  if PartyPage then
  begin
    LoadPartyWidgets;
    Exit;
  end;
  AllowGrid := true;
  AddSelectSlide('SING_OPTIONS_ADVANCED_SCREENFADE', Ini.ScreenFade, IScreenFadeTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_EFFECTSING', Ini.EffectSing, IEffectSingTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_ONSONGCLICK', Ini.OnSongClick, IOnSongClickTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_ASKBEFOREDEL', Ini.AskBeforeDel, IAskbeforeDelTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_SINGSCORES', Ini.SingScores, ISingScoresTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_DUETSCORES', Ini.DuetScores, IDuetScoresTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_TOPSCORES', Ini.TopScores, ITopScoresTranslated);

  PartyButton := AddSubmenu('PARTY_SETUP_DEFAULTS');

  DefaultSuffix := ' (' + Language.Translate('OPTION_VALUE_DEFAULT') + ')';
  for Weight := Low(WeightOptions) to High(WeightOptions) do
    WeightOptions[Weight] := IntToStr(Weight) + '%';

  AddSection('SYNCER_SECTION');
  AddSelectSlide('EXTERNAL_SONG_SEARCH', Ini.ExternalSongSearch,
    [Language.Translate('OPTION_VALUE_OFF'), Language.Translate('OPTION_VALUE_ON')]);
  SyncerPortButton := AddButton('SYNCER_PORT');
  UpdateSyncerPort;
  SyncerFolderButton := AddButton('SYNCER_ADD_FOLDER');
  AddSection('EXTERNAL_SONG_TOOLS');
  AddSelectSlide('EXTERNAL_SONG_EDITOR', Ini.ExternalSongEditor,
    [Language.Translate('OPTION_VALUE_OFF'), IExternalSongEditor[1], IExternalSongEditor[2],
     Language.Translate('EXTERNAL_SONG_CUSTOM')]);
  EditorPathButton := AddButton('EXTERNAL_SONG_EDITOR_PATH');

  AddSection('SING_OPTIONS_ADVANCED_SCORING');
  AddSelectSlide('SING_OPTIONS_ADVANCED_SHOW_RAP_SCORE', Ini.ShowRapScore, ITabsTranslated);
  for NoteType := Low(TNoteType) to High(TNoteType) do
  begin
    Weight := StandardScoreFactor[NoteType];
    WeightOptions[Weight] := WeightOptions[Weight] + DefaultSuffix;
    AddSelectSlide('SING_OPTIONS_ADVANCED_SCORE_WEIGHT_' +
      UpperCase(ScoreFactorName[NoteType]), ScoreFactor[NoteType], WeightOptions);
    WeightOptions[Weight] := IntToStr(Weight) + '%';
  end;
end;

end.
