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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/branches/experimental/Lua/src/screens/UScreenPartyOptions.pas $
 * $Id: UScreenPartyOptions.pas 2036 2009-12-14 20:59:44Z whiteshark0 $
 *}

unit UScreenPartyRounds;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UDisplay,
  UFiles,
  UMenu,
  UMusic,
  UParty,
  UPartyOptions,
  UThemes,
  sdl2,
  SysUtils;

type
  TScreenPartyRounds = class(TMenu)
    private
      Actual: integer;
      FDuplicatePromptName: UTF8String;

      FBoardPage: integer;
      FBoardKeys: array of integer;
      OptionChoice: array[0..6] of integer;
      FCountCaption: UTF8String;
      SelectRoundCount: cardinal;
      SelectRound: array [0..6] of cardinal;

      RoundCount, RoundCountChoice: integer;
      Round: array [0..6] of integer;
      RoundMode: array of integer;

      IModeNames: array of UTF8String;
      IModeIDs: array of integer;
      RoundSettings: array of TPartyOptionValues;
      RoundSettingsMode: array of integer;
      FRandomSettings: TPartyOptionValues;
      FirstRandomOption: integer;
      EditingSettings, EditingValues: TPartyOptionValues;
      EditingInteraction, EditingMode, EditingOption, LastOption, ContinueLegend: integer;

      EditKeys: array[0..6] of integer;
      EditSlot, HintCap, HintLabel, HideCap, HideLabel: integer;
      procedure ShowTileOptions;
      procedure UpdateInterface;
      procedure UpdateRoundSlide(Row: integer);
      procedure ShowRoundOption;
      procedure RefreshRoundChoices;
      procedure FinishRoundOptions(Accept: boolean);
      function DefaultSettings(Mode: integer): TPartyOptionValues;
      procedure StartParty(const AcceptedDuplicate: UTF8String = '');
    public
      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
      procedure SetInteraction(Num: integer); override;
      procedure InteractNext; override;
      procedure InteractPrev; override;
      function Draw: boolean; override;
      function SelectedPartyModeId: integer;
      function EditingOptions: boolean;
  end;

const
  ID='ID_032';   //for help system

implementation

uses
  Math, URecentNames, UPartyConfiguredPlayback, UPartyConfiguredRules,
  UGraphic,
  UHelp,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UMenuSelectSlide,
  UPlaylist,
  USong,
  USongs,
  UUnicodeUtils;

function TScreenPartyRounds.EditingOptions: boolean;
begin
  Result := EditingInteraction >= 0;
end;

procedure TScreenPartyRounds.InteractNext;
var
  I: integer;
begin

  if Party.SessionFormat = pfTicTacToe then begin inherited InteractNext; Exit; end;
  if (Interaction = high(Theme.PartyRounds.SelectRound) + 1) and (Actual + Length(SelectRound) < RoundCount) then
  begin
    Actual := Actual + 1;

    // update slides
    for I := 0 to high(Theme.PartyRounds.SelectRound) do
      UpdateRoundSlide(I);

  end
  else
    inherited InteractNext;

end;

procedure TScreenPartyRounds.InteractPrev;
var
  I: integer;
begin

  if Party.SessionFormat = pfTicTacToe then begin inherited InteractPrev; Exit; end;
  if (Interaction = 1) and (Actual > 0) then
  begin
    Actual := Actual - 1;

    // update slides
    for I := 0 to high(Theme.PartyRounds.SelectRound) do
      UpdateRoundSlide(I);

  end
  else
    inherited InteractPrev;

end;

procedure TScreenPartyRounds.UpdateInterface;
  var
    I, OldLength, FirstChoice: integer;
begin
  OldLength := Length(RoundMode);
  if RoundCount > OldLength then
  begin
    SetLength(RoundMode, RoundCount);
    SetLength(RoundSettings, RoundCount);
    SetLength(RoundSettingsMode, RoundCount);
    for I := OldLength to RoundCount - 1 do
    begin
      RoundMode[I] := Party_Round_Random;
      RoundSettingsMode[I] := Party_Round_Random;
    end;
  end;
  Actual := Min(Actual, Max(0, RoundCount - Length(SelectRound)));
  FirstChoice := Max(1, RoundCount - 1);
  RoundCountChoice := RoundCount - FirstChoice;
  UpdateSelectSlideOptions(SelectRoundCount, CreateNumericOptionArray(FirstChoice, RoundCount + 1), RoundCountChoice);

  for I := 0 to High(SelectRound) do
    SelectsS[SelectRound[I]].Visible := (Actual + I < RoundCount);
end;

function TScreenPartyRounds.SelectedPartyModeId: integer;
var
  RoundIndex: integer;
begin
  Result := Party_Round_Random;
  if Party.SessionFormat = pfTicTacToe then Exit;
  if (Interaction <= 0) or (Interaction > Length(SelectRound)) then Exit;
  RoundIndex := Actual + Interaction - 1;
  if RoundIndex < RoundCount then Result := RoundMode[RoundIndex];
end;

function PartyOptionCaption(const Option: TPartyModeOption; Value: integer): UTF8String;
var
  Index: integer;
begin
  Index := PartyOptionIndex(Option, Value);
  if (Index >= 0) and (Index < Length(Option.ValueLabels)) and
     (Option.ValueLabels[Index] <> '') then
    Result := Language.Translate(Option.ValueLabels[Index])
  else
    Result := IntToStr(Value);
end;

function EffectCaption(const Options: TPartyModeOptions; const Settings: TPartyOptionValues;
  Key, Value: integer): UTF8String;
begin
  if (Key < High(Options)) and (Options[Key + 1].CoverageFor <> '') then
  begin
    if Value = 0 then Exit(Language.Translate('OPTION_VALUE_OFF'));
    if Value > 0 then Exit(Format(Language.Translate('PARTY_EFFECT_VALUES'), [Value, Settings[Key + 1]]));
  end;
  Result := PartyOptionCaption(Options[Key], Value);
end;

function ChangeCoverage(const Options: TPartyModeOptions; var Settings: TPartyOptionValues;
  Key: integer; Increase: boolean): boolean;
var
  Coverage: integer;
begin
  if (Key >= High(Options)) or (Options[Key + 1].CoverageFor = '') or
     (Settings[Key] <= 0) then Exit(false);
  Coverage := Settings[Key + 1];
  if Increase then Coverage := Min(100, (Coverage div 5 + 1) * 5)
  else Coverage := Max(0, ((Coverage - 1) div 5) * 5);
  Result := SetPartyOptionValue(Options, Settings, Key + 1, Coverage);
end;

function RoundOptionsMode(Mode: integer): integer;
var
  I: integer;
begin
  if Mode = Party_Round_Random then
    for I := 0 to High(Party.Modes) do
      if Party.Modes[I].Name = Party_Formation_Mode then Exit(I);
  Result := Mode;
end;

procedure TScreenPartyRounds.UpdateRoundSlide(Row: integer);
var
  RoundIndex, Entry, Mode, Value: integer;
  Settings: TPartyOptionValues;
  Captions: array of UTF8String;
begin
  RoundIndex := Actual + Row;
  if RoundIndex >= RoundCount then Exit;
  Captions := Copy(IModeNames);
  Round[Row] := 0;
  for Entry := 0 to High(Captions) do
  begin
    Mode := IModeIDs[Entry];
    if Mode = RoundMode[RoundIndex] then Round[Row] := Entry;
    Mode := RoundOptionsMode(Mode);
    if (Mode < 0) or (Length(Party.Modes[Mode].Options) = 0) then Continue;
    if (IModeIDs[Entry] = Mode) and (Party.Modes[Mode].ConfiguredKind = cpkRandom) then
    begin
      if RoundSettingsMode[RoundIndex] = Mode then Settings := RoundSettings[RoundIndex]
      else Settings := DefaultSettings(Mode);
      Captions[Entry] := ConfiguredPartyCaption(Party.Modes[Mode].Options, Settings,
        Default(TConfiguredPartyPlan));
      Continue;
    end
    else if Length(Party.Modes[Mode].Options) = 1 then
    begin
      Value := Party.Modes[Mode].Options[0].DefaultValue;
      if (RoundSettingsMode[RoundIndex] = Mode) and (Length(RoundSettings[RoundIndex]) > 0) then
        Value := RoundSettings[RoundIndex][0];
      Captions[Entry] := Captions[Entry] + ' - ' +
        PartyOptionCaption(Party.Modes[Mode].Options[0], Value);
    end;
  end;
  UpdateSelectSlideOptions(SelectRound[Row], Captions, Round[Row]);
  SelectsS[SelectRound[Row]].Text.Text := Format(Language.Translate('PARTY_SELECTMODE'), [RoundIndex + 1]);
end;

function TScreenPartyRounds.Draw: boolean;
var
  Mode: integer;
  Hint: UTF8String;
begin
  if HintCap >= 0 then
  begin
    Hint := '';
    Statics[HideCap].Visible := false;
    if EditingOptions then
    begin
      Mode := RoundOptionsMode(EditingMode);
      if (EditingOption < LastOption) and
         (Party.Modes[Mode].Options[EditingOption + 1].CoverageFor <> '') and
         (EditingSettings[EditingOption] > 0) then
      begin
        Statics[HintCap].KeyCap := '+/-';
        Hint := Language.Translate('PARTY_LINE_COVERAGE');
        Statics[HideCap].Visible := EditingMode = Party_Round_Random;
      end
      else if EditingMode = Party_Round_Random then
      begin
        Statics[HintCap].KeyCap := 'Del';
        Hint := Language.Translate('PARTY_HIDE_SETTING');
      end
      else
      begin
        Statics[HintCap].KeyCap := 'Esc';
        Hint := Language.Translate('PARTY_CANCEL_EDIT');
      end;
    end
    else if (Interaction > 0) and (Party.SessionFormat = pfTicTacToe) then
    begin
      Mode := FBoardPage * Length(SelectRound) + Interaction - 1;
      if (Mode < Length(FBoardKeys)) and (FRandomSettings[FBoardKeys[Mode]] > 0) and
         (FBoardKeys[Mode] < High(FRandomSettings)) and
         (Party.Modes[RoundOptionsMode(Party_Round_Random)].Options[FBoardKeys[Mode] + 1].CoverageFor <> '') then
      begin
        Statics[HintCap].KeyCap := '+/-';
        Hint := Language.Translate('PARTY_LINE_COVERAGE');
      end;
    end
    else if Party.SessionFormat <> pfTicTacToe then
    begin
      Mode := RoundOptionsMode(SelectedPartyModeId);
      if (Mode >= 0) and (Length(Party.Modes[Mode].Options) > 0) then
      begin
        Statics[HintCap].KeyCap := 'Tab';
        if SelectedPartyModeId = Party_Round_Random then
        begin
          if FirstRandomOption >= 0 then Hint := Language.Translate('PARTY_ALL_RANDOM');
        end
        else
          Hint := Language.Translate('PARTY_EDIT_OPTIONS');
      end;
    end;
    Text[HideLabel].Visible := Statics[HideCap].Visible;
    if Statics[HideCap].Visible then
      Text[HintLabel].SingleLineWidth := Max(1, Statics[HideCap].Texture.X - Text[HintLabel].X - 6)
    else Text[HintLabel].SingleLineWidth := Max(1, 796 - Text[HintLabel].X);
    Statics[HintCap].Visible := Hint <> '';
    Text[HintLabel].Visible := Hint <> '';
    if Text[HintLabel].Text <> Hint then Text[HintLabel].Text := Hint;
  end;
  Result := inherited Draw;
end;

procedure TScreenPartyRounds.ShowRoundOption;
var
  RoundIndex, Mode, Value, Count, I, Row, Page, Key: integer;
  Captions: array of UTF8String;
  Candidate, Keys: TPartyOptionValues;
  Options: TPartyModeOptions;
  Heading: UTF8String;
begin
  RoundIndex := Actual + EditingInteraction - 1;
  Mode := RoundOptionsMode(EditingMode);
  Options := Party.Modes[Mode].Options;
  if ContinueLegend >= 0 then
    Text[ContinueLegend].Text := Language.Translate('PARTY_APPLY_EDIT');
  // Keep the originating round separate from the cursor in the settings list.
  SetLength(Keys, LastOption + 1);
  Count := 0;
  for I := 0 to LastOption do
    if (Options[I].CoverageFor = '') and ((EditingMode <> Party_Round_Random) or
       Ini.PartyCanEdit(PartyOptionGroup(Options, I))) then
    begin
      if I = EditingOption then EditSlot := Count;
      Keys[Count] := I;
      Inc(Count);
    end;
  Page := EditSlot div Length(SelectRound);
  EditSlot := EditSlot mod Length(SelectRound);
  if EditingMode = Party_Round_Random then
    Heading := Language.Translate('PARTY_ALL_RANDOM')
  else
    Heading := Format(Language.Translate('PARTY_SELECTMODE'), [RoundIndex + 1]);
  SelectsS[SelectRoundCount].Text.Text := Heading;
  RoundCountChoice := 0;
  UpdateSelectSlideOptions(SelectRoundCount, [Format('%d / %d',
    [Page + 1, (Count + High(SelectRound)) div Length(SelectRound)])], RoundCountChoice);
  for Row := 0 to High(SelectRound) do
  begin
    I := Page * Length(SelectRound) + Row;
    SelectsS[SelectRound[Row]].Visible := I < Count;
    if I >= Count then Continue;
    Key := Keys[I];
    EditKeys[Row] := Key;
    with SelectsS[SelectRound[Row]] do
    begin
      Text.SingleLineWidth := Max(1, GetX + GetW - GetSBGW - Text.X - 8);
      Text.Text := StringReplace(Language.Translate(Options[Key].LabelText), ' (%)', '', []);
    end;
    SetLength(Captions, 0);
    OptionChoice[Row] := 0;
    for Value in Options[Key].Values do
    begin
      if Key = EditingOption then
      begin
        Candidate := Copy(EditingSettings);
        if not SetPartyOptionValue(Options, Candidate, Key, Value) then Continue;
      end
      else if Value <> EditingSettings[Key] then Continue;
      I := Length(Captions);
      SetLength(Captions, I + 1);
      Captions[I] := EffectCaption(Options, EditingSettings, Key, Value);
      if Key = EditingOption then
      begin
        SetLength(EditingValues, I + 1);
        EditingValues[I] := Value;
      end;
      if Value = EditingSettings[Key] then OptionChoice[Row] := I;
    end;
    UpdateSelectSlideOptions(SelectRound[Row], Captions, OptionChoice[Row]);
  end;
  inherited SetInteraction(EditSlot + 1);
end;

procedure TScreenPartyRounds.SetInteraction(Num: integer);
begin
  if EditingOptions and (Length(EditingSettings) > 0) then
  begin
    // Mouse hover selects a slide before OnClick dispatches Left or Right.
    if (Num < 1) or (Num > Length(SelectRound)) or
       not SelectsS[SelectRound[Num - 1]].Visible then Exit;
    if Num <> EditSlot + 1 then
    begin
      EditingOption := EditKeys[Num - 1];
      ShowRoundOption;
      Exit;
    end;
  end;
  inherited SetInteraction(Num);
end;

procedure TScreenPartyRounds.FinishRoundOptions(Accept: boolean);
var
  RoundIndex, Mode, Row: integer;
begin
  if Accept then
  begin
    RoundIndex := Actual + EditingInteraction - 1;
    if EditingMode = Party_Round_Random then
    begin
      FRandomSettings := Copy(EditingSettings);
      Party.FormationDefaults := Copy(FRandomSettings);
      Mode := RoundOptionsMode(Party_Round_Random);
      if Mode >= 0 then Ini.SavePartyRandomOptions(Party.Modes[Mode].Options, FRandomSettings);
    end
    else
    begin
      RoundSettingsMode[RoundIndex] := RoundMode[RoundIndex];
      RoundSettings[RoundIndex] := EditingSettings;
    end;
  end;
  EditingSettings := nil;
  EditingValues := nil;
  SelectsS[SelectRoundCount].Text.Text := FCountCaption;
  UpdateInterface;
  for Row := 0 to High(SelectRound) do
  begin
    SelectsS[SelectRound[Row]].Text.SingleLineWidth := 0;
    if Actual + Row < RoundCount then UpdateRoundSlide(Row);
  end;
  if ContinueLegend >= 0 then
    Text[ContinueLegend].Text := Language.Translate('PARTY_ROUNDS_LEGEND_CONTINUE');
  SetInteraction(EditingInteraction);
  EditingInteraction := -1;
end;

function TScreenPartyRounds.DefaultSettings(Mode: integer): TPartyOptionValues;
begin
  if Mode >= 0 then
    Result := ResolvePartyOptions(Party.Modes[Mode].Options, nil)
  else
    Result := nil;
end;

function PartyGroupCaption(const Options: TPartyModeOptions; Index: integer): UTF8String;
var I: integer; Key: UTF8String;
begin
  Key := PartyOptionGroup(Options, Index);
  for I := 0 to High(Options) do
    if Options[I].Key = Key then
    begin
      if Options[I].MaximumKey <> '' then Exit(Language.Translate('PARTY_TARGET_RANGE'));
      Exit(Language.Translate(Options[I].LabelText));
    end;
  Result := Language.Translate(Options[Index].LabelText);
end;

procedure OnHidePartySetting(Proceed: boolean; Data: Pointer);
var
  Setup: TScreenPartyRounds;
  Options: TPartyModeOptions;
  Group, List: string;
begin
  Setup := TScreenPartyRounds(Data);
  if not Proceed or not Setup.EditingOptions or (Setup.EditingMode <> Party_Round_Random) then Exit;
  Options := Party.FormationOptions;
  Group := PartyOptionGroup(Options, Setup.EditingOption);
  List := StringReplace(',' + Ini.PartyEditable + ',', ',' + Group + ',', ',', [rfReplaceAll]);
  Ini.PartyEditable := Copy(List, 2, Length(List) - 2);
  Setup.FinishRoundOptions(true);
  Setup.RefreshRoundChoices;
end;

procedure OnDuplicatePartyName(Proceed: boolean; Data: Pointer);
var Setup: TScreenPartyRounds;
begin
  Setup := TScreenPartyRounds(Data);
  if Proceed then Setup.StartParty(Setup.FDuplicatePromptName);
end;

procedure TScreenPartyRounds.StartParty(const AcceptedDuplicate: UTF8String);
  var
    GameRounds: ARounds;
    Settings: TPartyRoundOptionValues;
    I, MemberIndex: integer;
    Team: TParty_TeamInfo;
    Member: TParty_PlayerInfo;
    Names: TRecentNames;
    Duplicate: UTF8String;
begin
  MemberIndex := 0;
  for Team in Party.Teams do Inc(MemberIndex, Length(Team.Players));
  SetLength(Names, MemberIndex);
  MemberIndex := 0;
  for Team in Party.Teams do
    for Member in Team.Players do
    begin
      Names[MemberIndex] := Member.Name;
      Inc(MemberIndex);
    end;
  Duplicate := FirstDuplicatePlayerName(Names);
  if (Duplicate <> '') and (Duplicate <> AcceptedDuplicate) then
  begin
    FDuplicatePromptName := Duplicate;
    ScreenPopupCheck.ShowPopup(Format(Language.Translate('DUPLICATE_PLAYER_NAME_WARNING'),
      [Duplicate]), OnDuplicatePartyName, Self, false);
    Exit;
  end;
  if Party.SessionFormat = pfTicTacToe then
  begin
    Party.FormationDefaults := Copy(FRandomSettings);
    if Party.StartTicTacToe then
    begin
      I := RoundOptionsMode(Party_Round_Random);
      if I >= 0 then Ini.SavePartyRandomOptions(Party.Modes[I].Options, FRandomSettings, true);
      FadeTo(@ScreenPartyTicTacToe, SoundLib.Start);
    end
    else
      ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_MODES_FOR_CURRENT_SETUP'));
    Exit;
  end;

  SetLength(GameRounds, RoundCount);
  SetLength(Settings, Length(GameRounds));

  for I := 0 to High(GameRounds) do
  begin
    GameRounds[I] := RoundMode[I];
    if GameRounds[I] = RoundSettingsMode[I] then
      Settings[I] := RoundSettings[I]
    else
      Settings[I] := DefaultSettings(GameRounds[I]);
  end;

  // start party game
  Party.FormationDefaults := Copy(FRandomSettings);
  if Party.StartGame(GameRounds, Settings) then
  begin
    FadeTo(@ScreenPartyNewRound, SoundLib.Start);
  end
  else
  begin
    //error starting party game
    ScreenPopupError.ShowPopup(Language.Translate('ERROR_CAN_NOT_START_PARTY'));
  end;
end;

function TScreenPartyRounds.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var
  Mode, RoundIndex, Next: integer;
begin
  Result := true;
  if EditingInteraction >= 0 then
  begin
    if not PressedDown then Exit;
    Mode := RoundOptionsMode(EditingMode);
    case PressedKey of
      SDLK_LEFT, SDLK_RIGHT:
        begin
          SetInteraction(EditSlot + 1);
          AudioPlayback.PlaySound(SoundLib.Option);
          if PressedKey = SDLK_LEFT then InteractDec else InteractInc;
          SetPartyOptionValue(Party.Modes[Mode].Options, EditingSettings, EditingOption,
            EditingValues[OptionChoice[EditSlot]]);
          ShowRoundOption;
        end;
      SDLK_PLUS, SDLK_EQUALS, SDLK_KP_PLUS, SDLK_MINUS, SDLK_KP_MINUS:
        begin
          if ChangeCoverage(Party.Modes[Mode].Options, EditingSettings, EditingOption,
            (PressedKey <> SDLK_MINUS) and (PressedKey <> SDLK_KP_MINUS)) then
            ShowRoundOption;
        end;
      SDLK_UP, SDLK_DOWN, SDLK_TAB:
        if not Repeated then
        begin
          Next := EditingOption;
          repeat
            if PressedKey = SDLK_UP then Dec(Next) else Inc(Next);
          until (Next < 0) or (Next > LastOption) or
            ((Party.Modes[Mode].Options[Next].CoverageFor = '') and
             ((EditingMode <> Party_Round_Random) or Ini.PartyCanEdit(PartyOptionGroup(Party.Modes[Mode].Options, Next))));
          if (Next >= 0) and (Next <= LastOption) then
          begin
            EditingOption := Next;
            ShowRoundOption;
          end
          else if PressedKey = SDLK_TAB then FinishRoundOptions(true);
        end;
      SDLK_DELETE:
        if not Repeated and (EditingMode = Party_Round_Random) then
          ScreenPopupCheck.ShowPopup(Format(Language.Translate('PARTY_HIDE_SETTING_CONFIRM'),
            [PartyGroupCaption(Party.Modes[Mode].Options, EditingOption)]),
            OnHidePartySetting, Self, false);
      SDLK_RETURN:
        if not Repeated then FinishRoundOptions(true);
      SDLK_ESCAPE, SDLK_BACKSPACE: FinishRoundOptions(false);
    end;
    Exit;
  end;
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

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE:
        begin
          AudioPlayback.PlaySound(SoundLib.Back);
          FadeTo(@ScreenPartyPlayer);
        end;

      SDLK_TAB:
      begin
        if Repeated then Exit;
        if Party.SessionFormat = pfTicTacToe then Exit;
        // The count row opens the shared pool without borrowing a numbered round.
        if (Interaction < 0) or (Interaction > Length(SelectRound)) or
           (Actual + Interaction - 1 >= RoundCount) then Exit;
        Mode := RoundOptionsMode(SelectedPartyModeId);
        if (Mode >= 0) and (Length(Party.Modes[Mode].Options) > 0) then
        begin
          EditingMode := SelectedPartyModeId;
          if (EditingMode = Party_Round_Random) and (FirstRandomOption < 0) then Exit;
          EditingInteraction := Interaction;
          if EditingMode = Party_Round_Random then EditingOption := FirstRandomOption
          else EditingOption := 0;
          LastOption := High(Party.Modes[Mode].Options);
          if (SelectedPartyModeId <> Party_Round_Random) and (Party.Modes[Mode].SingingOptionCount > 0) then
            LastOption := Party.Modes[Mode].SingingOptionCount - 1;
          RoundIndex := Actual + EditingInteraction - 1;
          if EditingMode = Party_Round_Random then
            EditingSettings := Copy(FRandomSettings)
          else if RoundSettingsMode[RoundIndex] = Mode then
            EditingSettings := Copy(RoundSettings[RoundIndex])
          else
            EditingSettings := DefaultSettings(Mode);
          ShowRoundOption;
        end
        else
          ScreenPopupHelp.ShowPopup();
      end;

      SDLK_RETURN:
        if not Repeated then StartParty;

      // Up and Down could be done at the same time,
      // but I don't want to declare variables inside
      // functions like this one, called so many times
      SDLK_PLUS, SDLK_EQUALS, SDLK_KP_PLUS, SDLK_MINUS, SDLK_KP_MINUS:
        if (Party.SessionFormat = pfTicTacToe) and (Interaction > 0) then
        begin
          Mode := RoundOptionsMode(Party_Round_Random);
          RoundIndex := FBoardPage * Length(SelectRound) + Interaction - 1;
          if (RoundIndex < Length(FBoardKeys)) and
             ChangeCoverage(Party.Modes[Mode].Options, FRandomSettings, FBoardKeys[RoundIndex],
               (PressedKey <> SDLK_MINUS) and (PressedKey <> SDLK_KP_MINUS)) then ShowTileOptions;
        end;
      SDLK_DOWN:    InteractNext;
      SDLK_UP:      InteractPrev;
      SDLK_RIGHT, SDLK_LEFT:
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          if Party.SessionFormat = pfTicTacToe then
          begin
            if PressedKey = SDLK_RIGHT then InteractInc else InteractDec;
            if Interaction > 0 then
            begin
              Mode := RoundOptionsMode(Party_Round_Random);
              RoundIndex := FBoardKeys[FBoardPage * Length(SelectRound) + Interaction - 1];
              SetPartyOptionValue(Party.Modes[Mode].Options, FRandomSettings, RoundIndex,
                Party.Modes[Mode].Options[RoundIndex].Values[OptionChoice[Interaction - 1]]);
            end;
            ShowTileOptions;
            Exit;
          end;
          if Interaction = 0 then
          begin
            if PressedKey = SDLK_RIGHT then Inc(RoundCount)
            else if RoundCount > 1 then Dec(RoundCount);
            UpdateInterface;
            for Mode := 0 to High(SelectRound) do UpdateRoundSlide(Mode);
          end
          else
          begin
            if PressedKey = SDLK_RIGHT then InteractInc else InteractDec;
            RoundMode[Actual + Interaction - 1] := IModeIDs[Round[Interaction - 1]];
          end;
        end;
    end;
  end;
end;

procedure TScreenPartyRounds.ShowTileOptions;
var
  Row, I, Key, Pages: integer;
  Options: TPartyModeOptions;
  Captions: array of UTF8String;
begin
  Options := Party.Modes[RoundOptionsMode(Party_Round_Random)].Options;
  Pages := (Length(FBoardKeys) + High(SelectRound)) div Length(SelectRound);
  SetLength(Captions, Pages);
  for I := 0 to Pages - 1 do Captions[I] := Format('%d / %d', [I + 1, Pages]);
  SelectsS[SelectRoundCount].Text.Text := Language.Translate('PARTY_SESSION_TIC_TAC_TOE');
  UpdateSelectSlideOptions(SelectRoundCount, Captions, FBoardPage);
  for Row := 0 to High(SelectRound) do
  begin
    I := FBoardPage * Length(SelectRound) + Row;
    SelectsS[SelectRound[Row]].Visible := I < Length(FBoardKeys);
    if I >= Length(FBoardKeys) then Continue;
    Key := FBoardKeys[I];
    with SelectsS[SelectRound[Row]] do
    begin
      Text.SingleLineWidth := Max(1, GetX + GetW - GetSBGW - Text.X - 8);
      Text.Text := StringReplace(Language.Translate(Options[Key].LabelText), ' (%)', '', []);
    end;
    SetLength(Captions, Length(Options[Key].Values));
    for I := 0 to High(Captions) do
      Captions[I] := EffectCaption(Options, FRandomSettings, Key, Options[Key].Values[I]);
    OptionChoice[Row] := PartyOptionIndex(Options[Key], FRandomSettings[Key]);
    UpdateSelectSlideOptions(SelectRound[Row], Captions, OptionChoice[Row]);
  end;
end;

constructor TScreenPartyRounds.Create;
var
  Cap: TThemeStatic;
  Caption: TThemeText;
  I: integer;

begin
  inherited Create;
  RoundCount := 7;
  EditingInteraction := -1;


  //Load Screen From Theme
  LoadFromTheme(Theme.PartyRounds);
  ContinueLegend := -1;
  for I := 0 to High(Theme.PartyRounds.Text) do
    if Text[I].Text = Language.Translate('PARTY_ROUNDS_LEGEND_CONTINUE') then
    begin
      ContinueLegend := I;
      Break;
    end;

  HintCap := -1;
  if ContinueLegend >= 0 then
    for I := 0 to High(Theme.PartyRounds.Statics) do
      if SameText(Theme.PartyRounds.Statics[I].Tex, 'ButtonEnter') then
      begin
        Cap := Theme.PartyRounds.Statics[I];
        Caption := Theme.PartyRounds.Text[ContinueLegend];
        Cap.X := Caption.X + 106;
        Cap.KeyCap := 'Tab';
        Caption.X := Cap.X + Cap.W + 8;
        HintCap := AddStatic(Cap);
        HintLabel := AddText(Caption);
        Cap.X := Caption.X + 105;
        Cap.KeyCap := 'Del';
        Caption.X := Cap.X + Cap.W + 8;
        Caption.Text := Language.Translate('PARTY_HIDE_SETTING');
        HideCap := AddStatic(Cap);
        HideLabel := AddText(Caption);
        Text[HideLabel].SingleLineWidth := Max(1, 796 - Caption.X);
        Break;
      end;

  Theme.PartyRounds.SelectRoundCount.oneItemOnly := true;
  Theme.PartyRounds.SelectRoundCount.showArrows := true;
  SelectRoundCount := AddSelectSlide(Theme.PartyRounds.SelectRoundCount, RoundCountChoice, ['7']);

  FCountCaption := SelectsS[SelectRoundCount].Text.Text;
  SetLength(IModeNames, 1);
  IModeNames[0] := '---';
  for I := 0 to high(Theme.PartyRounds.SelectRound) do
  begin
    Theme.PartyRounds.SelectRound[I].oneItemOnly := true;
    Theme.PartyRounds.SelectRound[I].showArrows := true;
    SelectRound[I] := AddSelectSlide(Theme.PartyRounds.SelectRound[I], Round[I], IModeNames);
    SelectsS[SelectRound[I]].Text.Text := Format(Language.Translate('PARTY_SELECTMODE'), [(I + 1)]);
  end;

  UpdateInterface;

  Interaction := 0;
  Actual := 0;
end;

procedure TScreenPartyRounds.RefreshRoundChoices;
var
  ModeList: AParty_ModeList;
  temp: TParty_RoundList;
  Available: array of boolean;
  I, J, RandomMode: integer;
begin
  FirstRandomOption := -1;
  RandomMode := RoundOptionsMode(Party_Round_Random);
  if RandomMode >= 0 then
    for I := 0 to High(Party.Modes[RandomMode].Options) do
      if Ini.PartyCanEdit(PartyOptionGroup(Party.Modes[RandomMode].Options, I)) then
      begin
        FirstRandomOption := I;
        Break;
      end;
  ModeList := Party.GetAvailableModes;
  // A hidden, disabled activity must not reappear as a manual choice.
  if RandomMode >= 0 then
    for I := High(ModeList) downto 1 do
      for J := 0 to High(FRandomSettings) do
        if (Party.Modes[ModeList[I].Index].SessionOption = Party.Modes[RandomMode].Options[J].Key) and
           (FRandomSettings[J] = 0) and not Ini.PartyCanEdit(Party.Modes[RandomMode].Options[J].Key) then
        begin
          Delete(ModeList, I, 1);
          Break;
        end;
  SetLength(Available, Length(Party.Modes));
  SetLength(IModeNames, Length(ModeList));
  SetLength(IModeIds, Length(ModeList));

  // sort
  for I := Length(ModeList) - 1 downto 1 do
  begin
    for J := 2 to i do
    begin
      If UTF8CompareText(ModeList[J - 1].Name, ModeList[J].Name) > 0 then
      begin
        temp := ModeList[J - 1];
        ModeList[J - 1] := ModeList[J];
        ModeList[J] := temp;
      end;
    end;
  end;

  for I := 0 to High(ModeList) do
  begin
    IModeNames[I] := ModeList[I].Name;
    IModeIds[I]   := ModeList[I].Index;
    if IModeIds[I] >= 0 then Available[IModeIds[I]] := true;
  end;

  for I := 0 to High(RoundMode) do
    if (RoundMode[I] >= 0) and ((RoundMode[I] > High(Available)) or not Available[RoundMode[I]]) then
      RoundMode[I] := Party_Round_Random;
  for I := 0 to High(SelectRound) do
    UpdateRoundSlide(I);
end;

procedure TScreenPartyRounds.OnShow;
  var
    I, J, RandomMode: integer;
begin
  inherited;
  SelectsS[SelectRoundCount].Text.Text := FCountCaption;
  for I := 0 to High(SelectRound) do
    SelectsS[SelectRound[I]].Text.SingleLineWidth := 0;
  if Length(Party.FormationDefaults) > 0 then
    FRandomSettings := Copy(Party.FormationDefaults)
  else
  begin
    RandomMode := RoundOptionsMode(Party_Round_Random);
    if RandomMode >= 0 then
      if Party.SessionFormat = pfRegular then
        FRandomSettings := Ini.LoadPartyRandomOptions(RandomPartySchema(Party.Modes[RandomMode].Options))
      else
        FRandomSettings := Ini.LoadPartyRandomOptions(Party.Modes[RandomMode].Options, true);
  end;

  if Party.SessionFormat = pfTicTacToe then
  begin
    RandomMode := RoundOptionsMode(Party_Round_Random);
    if RandomMode < 0 then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_MODES_FOR_CURRENT_SETUP'));
      Display.AbortScreenChange;
      Exit;
    end;
    with Party.Modes[RandomMode] do
    begin
      FRandomSettings := ResolvePartyOptions(Options, FRandomSettings);
      FBoardKeys := nil;
      // Keep the scoring choice visible alongside the target range.
      for J := 0 to 1 do
        for I := 0 to High(Options) do
          if (Options[I].CoverageFor = '') and ((Options[I].Key = 'personal_performance') = (J = 0)) and Party.BoardOption(Options[I].Key) then
          begin
            SetLength(FBoardKeys, Length(FBoardKeys) + 1);
            FBoardKeys[High(FBoardKeys)] := I;
          end;
    end;
    FBoardPage := 0;
    Interaction := 0;
    ShowTileOptions;
    Exit;
  end;

  if not Help.SetHelpID(ID) then
    Log.LogError('No Entry for Help-ID ' + ID + ' (ScreenPartyRounds)');

  // check if there are loaded modes
  if Party.ModesAvailable then
  begin
    UpdateInterface;

    RefreshRoundChoices;
  end
  else
  begin
    // no mode available for current player setup
    ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_MODES_FOR_CURRENT_SETUP'));
    Party.Clear;
    Display.AbortScreenChange;
  end;
end;

end.
