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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenPartyTournmentPlayer.pas $
 * $Id: $
 *}

unit UScreenPartyTournamentPlayer;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplay,
  UChallengeGroups,
  UFiles,
  UMenu,
  UMusic,
  UPartyTournament,
  UThemes,
  sdl2,
  SysUtils;

type
  TScreenPartyTournamentPlayer = class(TMenu)
    private
      SelectPlayers: cardinal;

      FRestoreNames: boolean;
      FNameDraft: array[0..ChallengeMaxEntrants - 1] of UTF8String;
      FPage, FPageFirst, FPageCount: integer;
      FMouseInput: boolean;
      function EditingName: boolean;
      function OnPageButton: boolean;
      procedure StorePage;
      procedure ChangePage(Page: integer);
      procedure UpdateInterface;
      procedure ConfirmPlayers;
      procedure StartTournament;
    public
      PlayersName: array of UTF8String;
      CountPlayer:   integer;

      Player1Name: cardinal;
      Player2Name: cardinal;
      Player3Name: cardinal;
      Player4Name: cardinal;
      Player5Name: cardinal;
      Player6Name: cardinal;
      Player7Name: cardinal;
      Player8Name: cardinal;
      Player9Name: cardinal;
      Player10Name: cardinal;
      Player11Name: cardinal;
      Player12Name: cardinal;
      Player13Name: cardinal;
      Player14Name: cardinal;
      Player15Name: cardinal;
      Player16Name: cardinal;

      constructor Create; override;
      function ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;
  end;

const
  ID='ID_036';   //for help system

implementation

uses
  URecentNames,
  UGraphic,
  UHelp,
  ULog,
  UMain,
  UIni, URecord,
  UUnicodeUtils,
  UScreenPartyOptions,
  ULanguage, Math;

function TScreenPartyTournamentPlayer.EditingName: boolean;
begin
  Result := (Interaction >= 0) and (Interactions[Interaction].Typ = iButton) and
    (Interactions[Interaction].Num < FPageCount);
end;

function TScreenPartyTournamentPlayer.OnPageButton: boolean;
begin
  Result := (CountPlayer + 2 > ChallengeBracketMaxEntrants) and (Interaction >= 0) and
    (Interactions[Interaction].Typ = iButton) and (Interactions[Interaction].Num = ChallengePageFields);
end;

procedure TScreenPartyTournamentPlayer.StorePage;
var
  I: integer;
begin
  for I := 0 to FPageCount - 1 do
  begin
    Button[I].Text[0].AcceptNameSuggestion;
    FNameDraft[FPageFirst + I] := Button[I].Text[0].Text;
  end;
end;

procedure TScreenPartyTournamentPlayer.ChangePage(Page: integer);
begin
  if (CountPlayer + 2 <= ChallengeBracketMaxEntrants) or (Page = FPage) then Exit;
  StorePage;
  FPage := Page;
  UpdateInterface;
  Interaction := 1;
  SetTextInput(true);
end;

procedure TScreenPartyTournamentPlayer.UpdateInterface;
var
  I, OtherFirst, OtherCount: integer;
  HasPages: boolean;
begin
  HasPages := CountPlayer + 2 > ChallengeBracketMaxEntrants;
  if not HasPages then FPage := 0;
  FPageCount := ChallengePageRange(CountPlayer + 2, FPage, FPageFirst);
  for I := 0 to High(Button) do
  begin
    Button[I].Visible := (I < FPageCount) or (HasPages and (I = ChallengePageFields));
    Button[I].Selectable := Button[I].Visible;
    Button[I].Text[0].Writable := I < FPageCount;
    Button[I].Text[0].NameEntryField := I < FPageCount;
    if I < FPageCount then Button[I].Text[0].Text := FNameDraft[FPageFirst + I];
  end;
  if HasPages then
  begin
    OtherCount := ChallengePageRange(CountPlayer + 2, 1 - FPage, OtherFirst);
    Button[ChallengePageFields].Text[0].Text := Format(Language.Translate('CHALLENGE_NAME_PAGE'),
      [OtherFirst + 1, OtherFirst + OtherCount]);
  end;
end;

procedure OnDuplicateTournamentName(Proceed: boolean; Data: Pointer);
begin
  if Proceed then TScreenPartyTournamentPlayer(Data).StartTournament;
end;

procedure TScreenPartyTournamentPlayer.ConfirmPlayers;
var
  I, MicCount: integer;
  Duplicate: UTF8String;
begin
  if CountPlayer + 2 > ChallengeBracketMaxEntrants then
  begin
    MicCount := AudioInputProcessor.ConsecutiveInputCount;
    if MicCount < ChallengeMinHeatSize then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('CHALLENGE_LARGE_NEEDS_MICS'));
      Exit;
    end;
  end;
  StorePage;
  SetLength(PlayersName, CountPlayer + 2);
  for I := 0 to High(PlayersName) do PlayersName[I] := FNameDraft[I];
  Duplicate := FirstDuplicatePlayerName(PlayersName);
  if Duplicate = '' then StartTournament
  else ScreenPopupCheck.ShowPopup(Format(Language.Translate('DUPLICATE_PLAYER_NAME_WARNING'),
    [Duplicate]), OnDuplicateTournamentName, Self, false);
end;

procedure TScreenPartyTournamentPlayer.StartTournament;
var
  I, Other: integer;
  Name: UTF8String;
begin
  for I := High(PlayersName) downto 0 do Ini.RememberUsedNames([PlayersName[I]]);
  Ini.SaveNames;
  for I := High(PlayersName) downto 1 do
  begin
    Other := Random(I + 1);
    Name := PlayersName[I];
    PlayersName[I] := PlayersName[Other];
    PlayersName[Other] := Name;
  end;
  PartyTournament.PlayersCount := Length(PlayersName);
  FRestoreNames := true;
  FadeTo(@ScreenPartyTournamentOptions, SoundLib.Start);
end;

function TScreenPartyTournamentPlayer.ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean;
begin
  Result := inherited;
  // only suppress special keys for now
  if GetNameTemplateIndexFromKey(PressedKey) <> -1 then
    if EditingName then
      SuppressKey := true
    else
      Result := false;
end;

function TScreenPartyTournamentPlayer.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var
  SDL_ModState:  word;
  isAlternate: boolean;
  TemplateIndex: integer;
  procedure IntNext;
  begin
    repeat
      InteractNext;
    until ((Interactions[Interaction].Typ = iSelectS) and
      SelectsS[Interactions[Interaction].Num].Visible) or
      (Button[Interactions[Interaction].Num].Visible);
    SetTextInput(EditingName);
  end;
  procedure IntPrev;
  begin
    repeat
      InteractPrev;
    until ((Interactions[Interaction].Typ = iSelectS) and
      SelectsS[Interactions[Interaction].Num].Visible) or
      (Button[Interactions[Interaction].Num].Visible);
    SetTextInput(EditingName);
  end;
begin
  Result := true;
  if not PressedDown then Exit;
  if HandleNameSuggestionKey(PressedKey) then Exit;

  if (PressedDown) then
    SDL_ModState := SDL_GetModState and (KMOD_LSHIFT + KMOD_RSHIFT
        + KMOD_LCTRL + KMOD_RCTRL + KMOD_LALT  + KMOD_RALT)
  else
    SDL_ModState := 0;

  // Key Down
  // check normal keys
  if EditingName then
  begin

    // check normal keys
    if (IsPrintableChar(CharCode)) then
    begin
      Button[Interactions[Interaction].Num].Text[0].TypeNameCharacter(UCS4ToUTF8String(CharCode));
      Exit;
    end;

    // check special keys
    isAlternate := (SDL_ModState = KMOD_LSHIFT) or (SDL_ModState = KMOD_RSHIFT);
    isAlternate := isAlternate or (SDL_ModState = KMOD_LALT); // legacy key combination
    case PressedKey of
      SDLK_F1, SDLK_F2, SDLK_F3, SDLK_F4, SDLK_F5, SDLK_F6,
      SDLK_F7, SDLK_F8, SDLK_F9, SDLK_F10, SDLK_F11, SDLK_F12:
        begin
          TemplateIndex := GetNameTemplateIndexFromKey(PressedKey);
          if (TemplateIndex >= 0) and (TemplateIndex <= High(Ini.NameTemplate)) then
            if isAlternate then
              Ini.NameTemplate[TemplateIndex] := Button[Interactions[Interaction].Num].Text[0].Text
            else
              Button[Interactions[Interaction].Num].Text[0].ApplyNameTemplate(Ini.NameTemplate[TemplateIndex]);
        end;
      SDLK_BACKSPACE:
        begin
          Button[Interactions[Interaction].Num].Text[0].DeleteNameCharacter;
        end;
    end;
  end
  else
  begin
    // check normal keys
    case PressedKey of
      SDLK_Q:
        begin
          Result := false;
          Exit;
        end;
    end;
  end;

  case PressedKey of
    SDLK_ESCAPE:
      begin
        Ini.SaveNames;
        AudioPlayback.PlaySound(SoundLib.Back);
        FadeTo(@ScreenPartyOptions);
      end;

    SDLK_TAB:
      begin
        ScreenPopupHelp.ShowPopup();
      end;

    SDLK_PAGEUP: ChangePage(0);
    SDLK_PAGEDOWN: ChangePage(1);
    SDLK_RETURN:
      if not Repeated then
        if OnPageButton then ChangePage(1 - FPage)
        else if not (FMouseInput and EditingName) then ConfirmPlayers;
    // Up and Down could be done at the same time,
    // but I don't want to declare variables inside
    // functions like this one, called so many times
    SDLK_DOWN:    IntNext;
    SDLK_UP:      IntPrev;
    SDLK_RIGHT:
      begin
        AudioPlayback.PlaySound(SoundLib.Option);
        if not EditingName and not OnPageButton then
        begin
          StorePage;
          InteractInc;
          UpdateInterface;
        end;
      end;
    SDLK_LEFT:
      begin
        AudioPlayback.PlaySound(SoundLib.Option);
        if not EditingName and not OnPageButton then
        begin
          StorePage;
          InteractDec;
          UpdateInterface;
        end;
      end;
  end;
end;

function TScreenPartyTournamentPlayer.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  FMouseInput := true;
  try
    Result := inherited ParseMouse(MouseButton, BtnDown, X, Y);
  finally
    FMouseInput := false;
  end;
  SetTextInput(EditingName);
end;

constructor TScreenPartyTournamentPlayer.Create;
var
  TournamentPlayerOptions: TUTF8StringArray;
  I: integer;
begin
  inherited Create;

  LoadFromTheme(Theme.PartyTournamentPlayer);

  TournamentPlayerOptions := CreateNumericOptionArray(2, ChallengeMaxEntrants);

  Theme.PartyTournamentPlayer.SelectPlayers.oneItemOnly := true;
  Theme.PartyTournamentPlayer.SelectPlayers.showArrows := true;
  SelectPlayers := AddSelectSlide(Theme.PartyTournamentPlayer.SelectPlayers, CountPlayer, TournamentPlayerOptions);

  AddButton(Theme.PartyTournamentPlayer.Player1Name);
  AddButton(Theme.PartyTournamentPlayer.Player2Name);
  AddButton(Theme.PartyTournamentPlayer.Player3Name);
  AddButton(Theme.PartyTournamentPlayer.Player4Name);

  AddButton(Theme.PartyTournamentPlayer.Player5Name);
  AddButton(Theme.PartyTournamentPlayer.Player6Name);
  AddButton(Theme.PartyTournamentPlayer.Player7Name);
  AddButton(Theme.PartyTournamentPlayer.Player8Name);

  AddButton(Theme.PartyTournamentPlayer.Player9Name);
  AddButton(Theme.PartyTournamentPlayer.Player10Name);
  AddButton(Theme.PartyTournamentPlayer.Player11Name);
  AddButton(Theme.PartyTournamentPlayer.Player12Name);

  AddButton(Theme.PartyTournamentPlayer.Player13Name);
  AddButton(Theme.PartyTournamentPlayer.Player14Name);
  AddButton(Theme.PartyTournamentPlayer.Player15Name);
  AddButton(Theme.PartyTournamentPlayer.Player16Name);
  for I := 0 to High(Button) do
  begin
    Button[I].Text[0].Writable := true;
    Button[I].Text[0].NameEntryField := true;
  end;
  SetTextInput(false);

  Interaction := 0;

end;

procedure TScreenPartyTournamentPlayer.OnHide;
begin
  StopTextInput;
  inherited;
end;

procedure TScreenPartyTournamentPlayer.OnShow;
var
  I:    integer;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogError('No Entry for Help-ID ' + ID + ' (ScreenPartyPlayer)');

  PartyTournament.Clear;

  if not FRestoreNames then
  begin
    Interaction := 0;
    // Translate untouched legacy defaults, while retaining actual player names.
    FPage := 0;
    for I := 0 to High(FNameDraft) do
      if (Ini.Name[I] = 'Player' + IntToStr(I + 1)) or
        (Ini.Name[I] = 'Player ' + IntToStr(I + 1)) then
        FNameDraft[I] := IPlayerTranslated[I]
      else FNameDraft[I] := Ini.Name[I];

  end;
  FRestoreNames := false;

  UpdateInterface;
  SetTextInput(EditingName);

end;

end.
