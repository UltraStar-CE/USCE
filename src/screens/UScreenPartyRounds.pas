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
      FBoardChoice: array[0..6] of integer;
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
      EditingSettings, EditingValues: TPartyOptionValues;
      EditingRow, EditingOption, LastOption, OptionIndex, ContinueLegend: integer;

      procedure ShowTileOptions;
      procedure UpdateInterface;
      procedure UpdateRoundSlide(Row: integer);
      procedure ShowRoundOption;
      procedure FinishRoundOptions(Accept: boolean);
      function DefaultSettings(Mode: integer): TPartyOptionValues;
      procedure StartParty(const AcceptedDuplicate: UTF8String = '');
    public
      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
      procedure InteractNext; override;
      procedure InteractPrev; override;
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
  Result := EditingRow >= 0;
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
      Captions[Entry] := '[Tab] ' + ConfiguredPartyCaption(Party.Modes[Mode].Options, Settings,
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
    if IModeIDs[Entry] = Party_Round_Random then
      Captions[Entry] := Format(Language.Translate('PARTY_RANDOM_OPTIONS_HINT'), [Captions[Entry]])
    else
      Captions[Entry] := Format(Language.Translate('PARTY_MODE_OPTIONS_HINT'), [Captions[Entry]]);
  end;
  UpdateSelectSlideOptions(SelectRound[Row], Captions, Round[Row]);
  SelectsS[SelectRound[Row]].Text.Text := Format(Language.Translate('PARTY_SELECTMODE'), [RoundIndex + 1]);
end;

procedure TScreenPartyRounds.ShowRoundOption;
var
  RoundIndex, Mode, Value, Count: integer;
  Captions: array of UTF8String;
  Candidate: TPartyOptionValues;
begin
  RoundIndex := Actual + EditingRow;
  Mode := RoundOptionsMode(RoundMode[RoundIndex]);
  if ContinueLegend >= 0 then
    if EditingOption < LastOption then
      Text[ContinueLegend].Text := Language.Translate('PARTY_MODE_OPTION_NEXT')
    else
      Text[ContinueLegend].Text := Language.Translate('PARTY_MODE_OPTION_APPLY');
  with Party.Modes[Mode].Options[EditingOption] do
  begin
    SetLength(Captions, Length(Values));
    SetLength(EditingValues, Length(Values));
    OptionIndex := 0;
    Count := 0;
    for Value in Values do
    begin
      Candidate := Copy(EditingSettings);
      if not SetPartyOptionValue(Party.Modes[Mode].Options, Candidate, EditingOption, Value) then
        Continue;
      Captions[Count] := PartyOptionCaption(Party.Modes[Mode].Options[EditingOption], Value);
      EditingValues[Count] := Value;
      if Value = EditingSettings[EditingOption] then OptionIndex := Count;
      Inc(Count);
    end;
    SetLength(Captions, Count);
    SetLength(EditingValues, Count);
    UpdateSelectSlideOptions(SelectRound[EditingRow], Captions, OptionIndex);
    SelectsS[SelectRound[EditingRow]].Text.Text := Language.Translate(LabelText);
  end;
end;

procedure TScreenPartyRounds.FinishRoundOptions(Accept: boolean);
var
  RoundIndex, Mode: integer;
begin
  if Accept then
  begin
    RoundIndex := Actual + EditingRow;
    if RoundMode[RoundIndex] = Party_Round_Random then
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
  UpdateRoundSlide(EditingRow);
  if ContinueLegend >= 0 then
    Text[ContinueLegend].Text := Language.Translate('PARTY_ROUNDS_LEGEND_CONTINUE');
  SetInteraction(EditingRow + 1);
  EditingRow := -1;
end;

function TScreenPartyRounds.DefaultSettings(Mode: integer): TPartyOptionValues;
begin
  if Mode >= 0 then
    Result := ResolvePartyOptions(Party.Modes[Mode].Options, nil)
  else
    Result := nil;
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
      FadeTo(@ScreenPartyTicTacToe, SoundLib.Start)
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
  Mode, RoundIndex: integer;
begin
  Result := true;
  if EditingRow >= 0 then
  begin
    if not PressedDown then Exit;
    RoundIndex := Actual + EditingRow;
    Mode := RoundOptionsMode(RoundMode[RoundIndex]);
    case PressedKey of
      SDLK_LEFT, SDLK_RIGHT:
        begin
          SetInteraction(EditingRow + 1);
          AudioPlayback.PlaySound(SoundLib.Option);
          if PressedKey = SDLK_LEFT then InteractDec else InteractInc;
          if not SetPartyOptionValue(Party.Modes[Mode].Options, EditingSettings, EditingOption,
            EditingValues[OptionIndex]) then
            ShowRoundOption;
        end;
      SDLK_TAB:
        if not Repeated then
          if EditingOption < LastOption then
          begin
            Inc(EditingOption);
            ShowRoundOption;
          end
          else
            FinishRoundOptions(true);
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
        if (Interaction <= 0) or (Interaction > Length(SelectRound)) or
           (Actual + Interaction - 1 >= RoundCount) then Exit;
        Mode := RoundOptionsMode(SelectedPartyModeId);
        if (Mode >= 0) and (Length(Party.Modes[Mode].Options) > 0) then
        begin
          EditingRow := Interaction - 1;
          EditingOption := 0;
          LastOption := High(Party.Modes[Mode].Options);
          if (SelectedPartyModeId <> Party_Round_Random) and (Party.Modes[Mode].SingingOptionCount > 0) then
            LastOption := Party.Modes[Mode].SingingOptionCount - 1;
          RoundIndex := Actual + EditingRow;
          if RoundMode[RoundIndex] = Party_Round_Random then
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
                Party.Modes[Mode].Options[RoundIndex].Values[FBoardChoice[Interaction - 1]]);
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
      Text.Text := Language.Translate(Options[Key].LabelText);
    end;
    SetLength(Captions, Length(Options[Key].Values));
    for I := 0 to High(Captions) do
      Captions[I] := PartyOptionCaption(Options[Key], Options[Key].Values[I]);
    FBoardChoice[Row] := PartyOptionIndex(Options[Key], FRandomSettings[Key]);
    UpdateSelectSlideOptions(SelectRound[Row], Captions, FBoardChoice[Row]);
  end;
end;

constructor TScreenPartyRounds.Create;
var
  I: integer;

begin
  inherited Create;
  RoundCount := 7;
  EditingRow := -1;


  //Load Screen From Theme
  LoadFromTheme(Theme.PartyRounds);
  ContinueLegend := -1;
  for I := 0 to High(Theme.PartyRounds.Text) do
    if Text[I].Text = Language.Translate('PARTY_ROUNDS_LEGEND_CONTINUE') then
    begin
      ContinueLegend := I;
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

procedure TScreenPartyRounds.OnShow;
  var
    ModeList: AParty_ModeList;
    temp: TParty_RoundList;
    Available: array of boolean;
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
          if ((Options[I].Key = 'personal_performance') = (J = 0)) and Party.BoardOption(Options[I].Key) then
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

    ModeList := Party.GetAvailableModes;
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
