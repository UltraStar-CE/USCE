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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenPartyPlayer.pas $
 * $Id: UScreenPartyPlayer.pas 2201 2010-03-15 21:14:51Z brunzelchen $
 *}

unit UScreenPartyPlayer;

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
  fpjson, UNote,
  UParty, UPartyOptions, UPartyLobby,
  UScreenSingController,
  UScreenPartyNewRound,
  UScreenPartyScore,
  UScreenPartyWin,
  UThemes,
  sdl2,
  SysUtils;

const
  SetupTeamRows = 3;       // Team fields provided by the desktop setup theme.
  SetupPlayersPerTeam = 4;  // Player fields provided by the desktop setup theme.

type
  TScreenPartyPlayer = class(TMenu)
    private
      CountTeams: integer;
      CountPlayer: array [0..2] of integer;

      SelectTeams:     cardinal;
      SelectPlayers: array [0..2] of cardinal;
      FLobbyOpen: boolean;
      FLobbyCheckTick: QWord;
      FLobby: TPartyLobby;
      FCachedSetupValid: boolean;
      FCachedTeamNames: array[0..SetupTeamRows-1] of UTF8String;
      FCachedPlayerNames: array[0..SetupTeamRows-1, 0..SetupPlayersPerTeam-1] of UTF8String;
      FFormationId, FFormationRoom, FFormationOrganizer: UTF8String;
      FBetweenRounds: boolean;
      FFormationState: TJSONObject;
      FFormationSerial: QWord;
      FFormationHint: integer;
      FFormationBack: integer;
      procedure ToggleFormation;
      function FormationRoomMatches: boolean;
      procedure SendFormationOpen(Seed: TJSONObject);

      procedure RefreshFormationHint;
      procedure UpdateFormationPreview;
      procedure ShowClassicLegend(Visible: boolean);
      function ImportFormation(Draft: TJSONObject): string;
      function FinishParty(ManualSetup: boolean): boolean;
      procedure PublishSeats(Force: boolean = false);
    public
      Team1Name: cardinal;
      Player1Name: cardinal;
      Player2Name: cardinal;
      Player3Name: cardinal;
      Player4Name: cardinal;

      Team2Name: cardinal;
      Player5Name: cardinal;
      Player6Name: cardinal;
      Player7Name: cardinal;
      Player8Name: cardinal;

      Team3Name: cardinal;
      Player9Name: cardinal;
      Player10Name: cardinal;
      Player11Name: cardinal;
      Player12Name: cardinal;

      function ClaimSeat(Claim: TJSONObject): string;
      procedure CloseFormation;
      procedure TransferFormation;
      procedure ToggleRosterEdit;
      function RosterEditOpen: boolean;
      function RosterEditReady: boolean;
      function ReceiveFormation(MessageObject: TJSONObject): string;
      function Draw: boolean; override;
      constructor Create; override;
      destructor Destroy; override;
      function ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;
      
      function NoRepeatColors(ColorP:integer; Interaction:integer; Pos:integer):integer;
      procedure TeamColorButton(K: integer; Interact: integer);
      procedure ShuffleNames(var PlayerNames: array of UTF8String);

      procedure UpdateInterface;
      procedure UpdateParty;
      procedure CacheCurrentSetup;
      procedure RestoreCachedSetup;
      procedure SaveCurrentSetup;

  end;

const
  ID='ID_031';   //for help system

implementation

uses
  Classes,
  UAvatars,
  UGraphic,
  UHelp,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UScreenPartyOptions, URemoteBridgeIPC,
  USkins,
  UUnicodeUtils;

var
  Num: array[0..2] of integer;

function IsDefaultPlayerName(const Name: UTF8String; Player: integer): boolean;
begin
  Result :=
    (Name = 'Player' + IntToStr(Player)) or
    (Name = 'Player ' + IntToStr(Player)) or
    (Name = IPlayerTranslated[Player - 1]) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_PLAYER') + IntToStr(Player)) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_PLAYER') + ' ' + IntToStr(Player));
end;

function IsDefaultTeamName(const Name: UTF8String; Team: integer): boolean;
begin
  Result :=
    (Name = 'Team' + IntToStr(Team)) or
    (Name = 'Team ' + IntToStr(Team)) or
    (Name = ITeamTranslated[Team - 1]) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_TEAM') + IntToStr(Team)) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_TEAM') + ' ' + IntToStr(Team));
end;

procedure TScreenPartyPlayer.CacheCurrentSetup;
var
  Team, Player: integer;
  TeamName, PlayerName: UTF8String;
begin
  for Team := 0 to High(FCachedTeamNames) do
  begin
    TeamName := Button[Team * 5].Text[0].Text;
    if IsDefaultTeamName(TeamName, Team + 1) then
      FCachedTeamNames[Team] := 'Team' + IntToStr(Team + 1)
    else
      FCachedTeamNames[Team] := TeamName;

    for Player := 0 to SetupPlayersPerTeam - 1 do
    begin
      PlayerName := Button[Team * 5 + Player + 1].Text[0].Text;
      if IsDefaultPlayerName(PlayerName, Team * SetupPlayersPerTeam + Player + 1) then
        FCachedPlayerNames[Team, Player] :=
          'Player' + IntToStr(Team * SetupPlayersPerTeam + Player + 1)
      else
        FCachedPlayerNames[Team, Player] := PlayerName;
    end;
  end;
  FCachedSetupValid := true;
end;

procedure TScreenPartyPlayer.RestoreCachedSetup;
var
  Team, Player: integer;
  TeamName, PlayerName: UTF8String;
begin
  for Team := 0 to High(FCachedTeamNames) do
  begin
    TeamName := FCachedTeamNames[Team];
    if IsDefaultTeamName(TeamName, Team + 1) then
      Button[Team * 5].Text[0].Text := ITeamTranslated[Team]
    else
      Button[Team * 5].Text[0].Text := TeamName;

    for Player := 0 to SetupPlayersPerTeam - 1 do
    begin
      PlayerName := FCachedPlayerNames[Team, Player];
      if IsDefaultPlayerName(PlayerName, Team * SetupPlayersPerTeam + Player + 1) then
        Button[Team * 5 + Player + 1].Text[0].Text :=
          IPlayerTranslated[Team * SetupPlayersPerTeam + Player]
      else
        Button[Team * 5 + Player + 1].Text[0].Text := PlayerName;
    end;
  end;
end;

procedure TScreenPartyPlayer.SaveCurrentSetup;
var
  I: integer;
begin
  // Save team names
  for I := 0 to 2 do
  begin
    if IsDefaultTeamName(Button[I * 5].Text[0].Text, I + 1) then
      Ini.NameTeam[I] := 'Team' + IntToStr(I + 1)
    else
      Ini.NameTeam[I] := Button[I * 5].Text[0].Text;
  end;

  // Save player names
  for I := 0 to 3 do
  begin
    if IsDefaultPlayerName(Button[I + 1].Text[0].Text, I + 1) then
      Ini.Name[I] := 'Player' + IntToStr(I + 1)
    else
      Ini.Name[I] := Button[I + 1].Text[0].Text;

    if IsDefaultPlayerName(Button[I + 6].Text[0].Text, I + 5) then
      Ini.Name[I + 4] := 'Player' + IntToStr(I + 5)
    else
      Ini.Name[I + 4] := Button[I + 6].Text[0].Text;

    if IsDefaultPlayerName(Button[I + 11].Text[0].Text, I + 9) then
      Ini.Name[I + 8] := 'Player' + IntToStr(I + 9)
    else
      Ini.Name[I + 8] := Button[I + 11].Text[0].Text;
  end;
end;

procedure TScreenPartyPlayer.UpdateInterface;
  var
    I: integer;
    Btn: integer;
begin
  SelectsS[SelectPlayers[2]].Visible := (CountTeams = 1);

  Btn := 0;
  for I := 0 to 2 do
  begin
    TeamColorButton(Num[I], I);

    if (CountTeams + 1 >= I) then
    begin
      Button[Btn + 0].Visible := true;
      Button[Btn + 1].Visible := (CountPlayer[I] + 1 >= 1);
      Button[Btn + 2].Visible := (CountPlayer[I] + 1 >= 2);
      Button[Btn + 3].Visible := (CountPlayer[I] + 1 >= 3);
      Button[Btn + 4].Visible := (CountPlayer[I] + 1 >= 4);
    end
    else
    begin
      Button[Btn + 0].Visible := false;
      Button[Btn + 1].Visible := false;
      Button[Btn + 2].Visible := false;
      Button[Btn + 3].Visible := false;
      Button[Btn + 4].Visible := false;
    end;
    Inc(Btn, 5);
  end;
end;

procedure TScreenPartyPlayer.UpdateParty;
var
    I, J: integer;
    Owner: UTF8String;
    PhoneMic: boolean;
begin

  PublishSeats;
  CacheCurrentSetup;

  // add teams to party

  for I := 0 to CountTeams + 1 do
  begin
    Party.AddTeam(Button[I * 5].Text[0].Text);

    for J := 0 to CountPlayer[I] do
    begin
      FLobby.GetClaim(I, J, Owner, PhoneMic);
      Party.AddPlayer(I, Button[I * 5 + 1 + J].Text[0].Text, Owner, PhoneMic);
    end;

  end;

  if not FinishParty(true) then
  begin
    ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_MODES_FOR_CURRENT_SETUP'));
    Party.Clear;
  end;
end;

function TScreenPartyPlayer.FinishParty(ManualSetup: boolean): boolean;
var
  I, J: integer;
  Col: TRGB;
begin
  Result := Party.ModesAvailable;
  if not Result then Exit;
  for I := 0 to High(Party.Teams) do
  begin
    if I <= High(Num) then Ini.TeamColor[I] := Num[I];
    Ini.SingColor[I] := Ini.TeamColor[I];
    AvatarPlayerTextures[I + 1] := NoAvatarTexture[I + 1];

    Col := GetPlayerColor(Ini.TeamColor[I]);

    if Skin.ColorizeDefaultAvatars then
    begin
      AvatarPlayerTextures[I + 1].ColR := Col.R;
      AvatarPlayerTextures[I + 1].ColG := Col.G;
      AvatarPlayerTextures[I + 1].ColB := Col.B;
    end;
  end;


  // MOD Colors
  Ini.SaveTeamColors;
  LoadTeamsColors;
  Theme.ThemePartyLoad;
  ScreenSong.ColorizeJokers;

  // Reload ScreenSing and ScreenScore because of player colors
  // TODO: do this better
  freeandnil(ScreenSing);
  freeandnil(ScreenPartyNewRound);
  freeandnil(ScreenPartyWin);
  freeandnil(ScreenPartyScore);

  Party.bPartyGame := true;
  PlayersPlay := Length(Party.Teams);

  ScreenSing := TScreenSingController.Create;
  ScreenPartyNewRound := TScreenPartyNewRound.Create;
  ScreenPartyWin := TScreenPartyWin.Create;
  ScreenPartyScore := TScreenPartyScore.Create;

  for I := High(Party.Teams) downto 0 do
  begin
    for J := High(Party.Teams[I].Players) downto 0 do
      Ini.RememberUsedNames([Party.Teams[I].Players[J].Name]);
    Ini.RememberUsedTeamNames([Party.Teams[I].Name]);
  end;
  if ManualSetup then SaveCurrentSetup;
  Ini.SaveNames;
  FadeTo(@ScreenPartyRounds, SoundLib.Start);
end;

function TScreenPartyPlayer.ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean;
begin
  Result := inherited;
  if ((PressedKey = SDLK_F8) and (RemoteBridgeIPC.PartyFormationSupported or (FFormationId <> ''))) or
     ((PressedKey = SDLK_F9) and (FFormationId <> '')) then
  begin
    SuppressKey := true;
    Exit(true);
  end;
  // only suppress special keys for now
  if GetNameTemplateIndexFromKey(PressedKey) <> -1 then
    if (Button[Interactions[Interaction].Num].Selected) then
      SuppressKey := true
    else
      Result := false;
end;

function TScreenPartyPlayer.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
  var
    SDL_ModState:  word;
    Team: integer;
    I, J, count: integer;
    randomNames: array of UTF8String; // new for randomizing names
  procedure IntNext;
  begin
    repeat
      InteractNext;
    until ((Interactions[Interaction].Typ = iSelectS) and
      SelectsS[Interactions[Interaction].Num].Visible) or
      (Button[Interactions[Interaction].Num].Visible);
    SetTextInput(Interactions[Interaction].Typ = iButton);
  end;
  procedure IntPrev;
  begin
    repeat
      InteractPrev;
    until ((Interactions[Interaction].Typ = iSelectS) and
      SelectsS[Interactions[Interaction].Num].Visible) or
      (Button[Interactions[Interaction].Num].Visible);
    SetTextInput(Interactions[Interaction].Typ = iButton);
  end;
  procedure HandleNameTemplate(const index: integer);
  var
    isAlternate: boolean;
  begin
    isAlternate := (SDL_ModState = KMOD_LSHIFT) or (SDL_ModState = KMOD_RSHIFT);
    isAlternate := isAlternate or (SDL_ModState = KMOD_LALT); // legacy key combination

    if isAlternate then Ini.NameTemplate[index] := Button[Interactions[Interaction].Num].Text[0].Text
    else Button[Interactions[Interaction].Num].Text[0].Text := Ini.NameTemplate[index];
  end;
  procedure HandleTemplateHotkey;
  var
    TemplateIndex: integer;
  begin
    TemplateIndex := GetNameTemplateIndexFromKey(PressedKey);
    if (TemplateIndex >= 0) and (TemplateIndex <= High(Ini.NameTemplate)) then
      HandleNameTemplate(TemplateIndex);
  end;
begin
  Result := true;
  if not PressedDown then Exit;
  if (PressedKey = SDLK_F8) and (RemoteBridgeIPC.PartyFormationSupported or (FFormationId <> '')) then
  begin
    if not Repeated then ToggleFormation;
    Exit;
  end;
  if FFormationId <> '' then
  begin
    if PressedKey = SDLK_ESCAPE then ToggleFormation
    else if (PressedKey = SDLK_F9) and not Repeated then TransferFormation;
    Exit;
  end;
  if HandleNameSuggestionKey(PressedKey) then Exit;

  if (PressedDown) then
    SDL_ModState := SDL_GetModState and (KMOD_LSHIFT + KMOD_RSHIFT
        + KMOD_LCTRL + KMOD_RCTRL + KMOD_LALT  + KMOD_RALT)
  else
    SDL_ModState := 0;

  // Key Down
  // check normal keys
  if (Interactions[Interaction].Typ = iButton) then
  begin

    // check normal keys
    if (IsPrintableChar(CharCode)) then
    begin
      Button[Interactions[Interaction].Num].Text[0].TypeNameCharacter(UCS4ToUTF8String(CharCode));
      Exit;
    end;

    // check special keys
    case PressedKey of
      SDLK_F1, SDLK_F2, SDLK_F3, SDLK_F4, SDLK_F5, SDLK_F6,
      SDLK_F7, SDLK_F8, SDLK_F9, SDLK_F10, SDLK_F11, SDLK_F12:
        HandleTemplateHotkey;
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
        SaveCurrentSetup;
        Ini.SaveNames;
        AudioPlayback.PlaySound(SoundLib.Back);
        FadeTo(@ScreenPartyOptions);
      end;

    SDLK_TAB:
      begin
        ScreenPopupHelp.ShowPopup();
      end;

    SDLK_RETURN: UpdateParty;

    // Up and Down could be done at the same time,
    // but I don't want to declare variables inside
    // functions like this one, called so many times
    SDLK_DOWN:
      begin
        if (Interaction in [1, 7, 13]) and (SDL_ModState = KMOD_LCTRL) then
        begin

          case Interaction of
            1: Team := 0;
            7: Team := 1;
            13: Team := 2;
          end;

          Num[Team] := Num[Team] - 1;
          Num[Team] := NoRepeatColors(Num[Team], Team, -1);
          TeamColorButton(Num[Team], Team);
        end
        else
          IntNext;
      end;
    SDLK_UP:
      begin
        if (Interaction in [1, 7, 13]) and (SDL_ModState = KMOD_LCTRL) then
        begin

          case Interaction of
            1: Team := 0;
            7: Team := 1;
            13: Team := 2;
          end;

          //Button[Team * 5].Text[0].Text := 'BUTTON ' + IntTostr(Team);

          Num[Team] := Num[Team] + 1;
          Num[Team] := NoRepeatColors(Num[Team], Team, 1);
          TeamColorButton(Num[Team], Team);
        end
        else
          IntPrev;
      end;
    SDLK_RIGHT:
      begin
        if (Interaction in [0,2,8,14]) then
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          InteractInc;
          UpdateInterface;

          if (Interaction = 0) then
          begin
            Num[2] := NoRepeatColors(Num[2], 2, 1);
            TeamColorButton(Num[2], 2);
          end;

        //CORRECT
        for I := 0 to 3 do
          IntNext;

        for I := 0 to 3 do
          IntPrev;

        end;
      end;
    SDLK_LEFT:
      begin
        if (Interaction in [0,2,8,14]) then
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          InteractDec;
          UpdateInterface;
        end;

        //CORRECT
        for I := 0 to 3 do
          IntNext;

        for I := 0 to 3 do
          IntPrev;

      end;
    SDLK_R:
      begin
        if (SDL_ModState = KMOD_LCTRL) then
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          //InteractDec;
          //UpdateInterface;

          count := 0;
          SetLength(randomNames, 12);

          // collect all player names
          for I := 0 to self.CountTeams+1 do
            for J := 0 to CountPlayer[I] do
            begin
              randomNames[count] := Button[5*I+J+1].Text[0].Text;
              inc(count);
            end;

          // shuffle player names
          SetLength(randomNames, count);
          ShuffleNames(randomNames);

          // set shuffled player names
          dec(count);
          for I := 0 to self.CountTeams+1 do
            for J := 0 to CountPlayer[I] do
            begin
              Button[5*I+J+1].Text[0].Text := randomNames[count];
              dec(count);
            end;
        end;
      end;
  end;
end;

function TScreenPartyPlayer.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  Result := true;
  if FFormationId <> '' then Exit;
  inherited ParseMouse(MouseButton, BtnDown, X, Y);
  SetTextInput(Interactions[Interaction].Typ = iButton);
end;

constructor TScreenPartyPlayer.Create;
var
  ButtonID: integer;
  I: integer;
  TeamOptions: TUTF8StringArray;
  PlayerOptions: TUTF8StringArray;
begin
  inherited Create;
  FLobby := TPartyLobby.Create;

  LoadFromTheme(Theme.PartyPlayer);
  FFormationHint := -1;
  FFormationBack := -1;
  for I := 0 to High(Theme.PartyPlayer.Text) do
  begin
    if Text[I].Text = Language.Translate('PARTY_PLAYER_DESC') then FFormationHint := I;
    if Text[I].Text = Language.Translate('SING_LEGEND_NAVIGATE') then FFormationBack := I;
  end;

  TeamOptions := CreateNumericOptionArray(2, 3);
  PlayerOptions := CreateNumericOptionArray(1, 4);

  Theme.PartyPlayer.SelectTeams.oneItemOnly := true;
  Theme.PartyPlayer.SelectTeams.showArrows := true;
  SelectTeams     := AddSelectSlide(Theme.PartyPlayer.SelectTeams, CountTeams, TeamOptions);

  Team1Name := AddButton(Theme.PartyPlayer.Team1Name);
  Button[Team1Name].Text[0].Writable := true;
  Button[Team1Name].Text[0].NameEntryField := true;
  Button[Team1Name].Text[0].TeamNameField := true;

  Theme.PartyPlayer.SelectPlayers1.oneItemOnly := true;
  Theme.PartyPlayer.SelectPlayers1.showArrows := true;
  SelectPlayers[0]  := AddSelectSlide(Theme.PartyPlayer.SelectPlayers1, CountPlayer[0], PlayerOptions);

  ButtonID := AddButton(Theme.PartyPlayer.Player1Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player2Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player3Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player4Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  Team2Name := AddButton(Theme.PartyPlayer.Team2Name);
  Button[Team2Name].Text[0].Writable := true;
  Button[Team2Name].Text[0].NameEntryField := true;
  Button[Team2Name].Text[0].TeamNameField := true;

  Theme.PartyPlayer.SelectPlayers2.oneItemOnly := true;
  Theme.PartyPlayer.SelectPlayers2.showArrows := true;
  SelectPlayers[1]  := AddSelectSlide(Theme.PartyPlayer.SelectPlayers2, CountPlayer[1], PlayerOptions);

  ButtonID := AddButton(Theme.PartyPlayer.Player5Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player6Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player7Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player8Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  Team3Name := AddButton(Theme.PartyPlayer.Team3Name);
  Button[Team3Name].Text[0].Writable := true;
  Button[Team3Name].Text[0].NameEntryField := true;
  Button[Team3Name].Text[0].TeamNameField := true;

  Theme.PartyPlayer.SelectPlayers3.oneItemOnly := true;
  Theme.PartyPlayer.SelectPlayers3.showArrows := true;
  SelectPlayers[2]  := AddSelectSlide(Theme.PartyPlayer.SelectPlayers3, CountPlayer[2], PlayerOptions);

  ButtonID := AddButton(Theme.PartyPlayer.Player9Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player10Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player11Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  ButtonID := AddButton(Theme.PartyPlayer.Player12Name);
  Button[ButtonID].Text[0].Writable := true;
  Button[ButtonID].Text[0].NameEntryField := true;

  Button[Team2Name].Text[0].Selected  := true;

  Interaction := 0;

  //Clear Selects
  CountTeams := 0;
  CountPlayer[0] := 0;
  CountPlayer[1] := 0;
  CountPlayer[2] := 0;
  FCachedSetupValid := false;
end;

destructor TScreenPartyPlayer.Destroy;
begin
  FreeAndNil(FFormationState);
  FLobby.Free;
  inherited;
end;

procedure TScreenPartyPlayer.RefreshFormationHint;
var
  Connected: boolean;
  RoomCode, Organizer, TextKey: UTF8String;
  Seq, Count, I: integer;
  People: TJSONData;
  Person: TJSONObject;
begin
  if FFormationHint < 0 then Exit;
  if FFormationId = '' then
  begin
    if RemoteBridgeIPC.PartyFormationSupported then TextKey := 'PARTY_FORMATION_HINT'
    else TextKey := 'PARTY_PLAYER_DESC';
    Text[FFormationHint].Text := Language.Translate(TextKey);
    Exit;
  end;
  RemoteBridgeIPC.GetRoomStatus(Connected, RoomCode, Seq, Count);
  if not Connected then
  begin
    Text[FFormationHint].Text := Language.Translate('PARTY_FORMATION_DISCONNECTED');
    Exit;
  end;
  Organizer := '';
  if Assigned(FFormationState) then
  begin
    People := FFormationState.Find('participants');
    if (People is TJSONArray) then
      for I := 0 to People.Count - 1 do
        if People.Items[I] is TJSONObject then
        begin
          Person := TJSONObject(People.Items[I]);
          if Person.Get('playerId', '') = FFormationState.Get('hostPlayerId', '') then
            Organizer := Person.Get('name', '');
        end;
  end;
  if Organizer = '' then
    Text[FFormationHint].Text := Format(Language.Translate('PARTY_FORMATION_WAIT'), [RoomCode])
  else
    Text[FFormationHint].Text := Format(Language.Translate('PARTY_FORMATION_HOST'), [RoomCode, Organizer]);
end;

procedure TScreenPartyPlayer.CloseFormation;
var
  Packet: TJSONObject;
begin
  if FFormationId = '' then Exit;
  Packet := TJSONObject.Create(['type', 'party.formation.close', 'lobbyId', FFormationId,
    'requestId', FFormationId + '-close']);
  try RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON); finally Packet.Free; end;
  FFormationId := '';
  FBetweenRounds := false;
  FFormationRoom := '';
  FreeAndNil(FFormationState);
  RestoreCachedSetup;
  ShowClassicLegend(true);
end;

procedure TScreenPartyPlayer.ShowClassicLegend(Visible: boolean);
var I: integer;
begin
  for I := 0 to High(Theme.PartyPlayer.Text) do
    if (Text[I].Text = Language.Translate('PARTY_PLAYER_ENTER_NAME')) or
       (Text[I].Text = Language.Translate('SING_LEGEND_CONTINUE')) then Text[I].Visible := Visible;
  if FFormationBack >= 0 then
    if Visible then Text[FFormationBack].Text := Language.Translate('SING_LEGEND_NAVIGATE')
    else Text[FFormationBack].Text := Language.Translate('PARTY_FORMATION_RETURN');
  for I := 0 to High(Theme.PartyPlayer.Statics) do
    if SameText(Theme.PartyPlayer.Statics[I].Tex, 'ButtonNavi') or
       SameText(Theme.PartyPlayer.Statics[I].Tex, 'ButtonAZ') or
       SameText(Theme.PartyPlayer.Statics[I].Tex, 'ButtonEnter') then Statics[I].Visible := Visible;
end;

procedure TScreenPartyPlayer.UpdateFormationPreview;
var
  Teams, People: TJSONData;
  Team, Person: TJSONObject;
  TeamId: UTF8String;
  I, J, PlayerCount, ButtonOffset: integer;
begin
  for I := 0 to High(Button) do Button[I].Visible := false;
  if not Assigned(FFormationState) then Exit;
  Teams := FFormationState.Find('teams');
  People := FFormationState.Find('participants');
  if not (Teams is TJSONArray) or not (People is TJSONArray) then Exit;
  for I := 0 to High(CountPlayer) do
  begin
    if (I >= Teams.Count) or not (Teams.Items[I] is TJSONObject) then Break;
    Team := TJSONObject(Teams.Items[I]);
    TeamId := Team.Get('id', '');
    ButtonOffset := I * (SetupPlayersPerTeam + 1);
    PlayerCount := 0;
    for J := 0 to People.Count - 1 do
      if People.Items[J] is TJSONObject then
      begin
        Person := TJSONObject(People.Items[J]);
        if (Person.Get('teamId', '') <> TeamId) or Person.Get('spectator', true) then Continue;
        Inc(PlayerCount);
        if PlayerCount > SetupPlayersPerTeam then Continue;
        Button[ButtonOffset + PlayerCount].Text[0].Text := Person.Get('name', '');
        Button[ButtonOffset + PlayerCount].Visible := true;
      end;
    Button[ButtonOffset].Text[0].Text := Format('%s (%d)', [Team.Get('name', ''), PlayerCount]);
    Button[ButtonOffset].Visible := true;
  end;
end;

function FormationOptions: TPartyModeOptions;
var
  Mode: TParty_ModeInfo;
begin
  for Mode in Party.Modes do
    if Mode.Name = Party_Formation_Mode then Exit(Mode.Options);
  Result := nil;
end;

function FormationSettings(BetweenRounds: boolean): TPartyModeOptions;
begin
  Result := nil;
  if not BetweenRounds then Result := Copy(FormationOptions);
  SetLength(Result, Length(Result) + 1);
  with Result[High(Result)] do
  begin
    Key := 'audience_reactions';
    LabelText := 'PARTY_OPTION_AUDIENCE_REACTIONS';
    Values := TPartyOptionValues.Create(0, 1);
    ValueLabels := TPartyOptionLabels.Create('OPTION_VALUE_OFF', 'OPTION_VALUE_ON');
    DefaultValue := Ord(Party.ReactionsEnabled);
  end;
end;

function FormationSchema(Options: TPartyModeOptions): TJSONObject;
var
  Entries, Choices: TJSONArray;
  Entry: TJSONObject;
  Option: TPartyModeOption;
  I: integer;
  Caption: UTF8String;
begin
  Entries := TJSONArray.Create;
  Result := TJSONObject.Create(['label', Language.Translate('PARTY_HOST_SETTINGS'),
    'options', Entries]);
  for Option in Options do
  begin
    Choices := TJSONArray.Create;
    Entry := TJSONObject.Create(['key', Option.Key, 'label', Language.Translate(Option.LabelText),
      'default', Option.DefaultValue, 'values', Choices]);
    if Option.MaximumKey <> '' then Entry.Add('maximum', Option.MaximumKey);
    if Option.ActivityKey <> '' then Entry.Add('activity', Option.ActivityKey);
    Entries.Add(Entry);
    for I := 0 to High(Option.Values) do
    begin
      Caption := IntToStr(Option.Values[I]);
      if (I < Length(Option.ValueLabels)) and (Option.ValueLabels[I] <> '') then
        Caption := Language.Translate(Option.ValueLabels[I]);
      Choices.Add(TJSONObject.Create(['value', Option.Values[I], 'label', Caption]));
    end;
  end;
end;

function ReadFormationDefaults(Value: TJSONData; const Options: TPartyModeOptions;
  out Settings: TPartyOptionValues): boolean;
var
  Item: TJSONData;
  Resolved: TPartyOptionValues;
  I: integer;
begin
  Settings := nil;
  if Value = nil then Exit(true);
  if not (Value is TJSONObject) or (Value.Count <> Length(Options)) then Exit(false);
  SetLength(Settings, Length(Options));
  for I := 0 to High(Options) do
  begin
    Item := TJSONObject(Value).Find(Options[I].Key);
    if not (Item is TJSONIntegerNumber) then Exit(false);
    Settings[I] := Item.AsInteger;
    if PartyOptionIndex(Options[I], Settings[I]) < 0 then Exit(false);
  end;
  Resolved := ResolvePartyOptions(Options, Settings);
  for I := 0 to High(Settings) do
    if Resolved[I] <> Settings[I] then Exit(false);
  Result := true;
end;

function TScreenPartyPlayer.FormationRoomMatches: boolean;
var
  Connected: boolean;
  Code: UTF8String;
  Revision, Players: integer;
begin
  RemoteBridgeIPC.GetRoomStatus(Connected, Code, Revision, Players);
  Result := Connected and (Code = FFormationRoom);
end;

procedure TScreenPartyPlayer.SendFormationOpen(Seed: TJSONObject);
var
  Packet: TJSONObject;
  Options: TPartyModeOptions;
  Connected: boolean;
  Revision, Players: integer;
begin
  RemoteBridgeIPC.GetRoomStatus(Connected, FFormationRoom, Revision, Players);
  if not Connected or (FFormationRoom = '') then
  begin
    Seed.Free;
    Exit;
  end;
  Inc(FFormationSerial);
  FFormationId := 'formation-' + IntToHex(GetTickCount64, 1) + '-' + UIntToStr(FFormationSerial);
  Packet := TJSONObject.Create(['type', 'party.formation.open', 'lobbyId', FFormationId,
    'requestId', FFormationId + '-open', 'maxTeams', IMaxPlayerCount,
    'maxPlayersPerTeam', IMaxPlayerCount, 'maxParticipants', IMaxPlayerCount * IMaxPlayerCount]);
  try
    Options := FormationSettings(Assigned(Seed));
    Packet.Add('roundSchema', FormationSchema(Options));
    if Assigned(Seed) then Packet.Add('betweenRounds', Seed);
    RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
  finally
    Packet.Free;
  end;
end;

function TScreenPartyPlayer.RosterEditOpen: boolean;
begin
  Result := FBetweenRounds and (FFormationId <> '');
end;

function TScreenPartyPlayer.RosterEditReady: boolean;
begin
  Result := RosterEditOpen and Assigned(FFormationState) and
    (FFormationState.Get('status', '') = 'ready');
end;

procedure TScreenPartyPlayer.ToggleRosterEdit;
var
  Seed, Entry: TJSONObject;
  TeamList, PhoneMembers: TJSONArray;
  Member: TParty_PlayerInfo;
  Team, LocalCount: integer;
begin
  if RosterEditOpen then
  begin
    CloseFormation;
    Exit;
  end;
  if not Party.CanEditRoster or not RemoteBridgeIPC.PartyRosterEditSupported then Exit;
  TeamList := TJSONArray.Create;
  Seed := TJSONObject.Create(['teams', TeamList, 'organizer', FFormationOrganizer]);
  for Team := 0 to High(Party.Teams) do
  begin
    if Party.Teams[Team].FormationId = '' then
      Party.Teams[Team].FormationId := 'team-' + IntToStr(Team + 1);
    LocalCount := 0;
    PhoneMembers := TJSONArray.Create;
    Entry := TJSONObject.Create(['id', Party.Teams[Team].FormationId, 'name', Party.Teams[Team].Name,
      'players', PhoneMembers]);
    TeamList.Add(Entry);
    for Member in Party.Teams[Team].Players do
      if Member.ParticipantId = '' then Inc(LocalCount)
      else PhoneMembers.Add(TJSONObject.Create(['playerId', Member.ParticipantId, 'phoneMic', Member.PhoneMic]));
    Entry.Add('localCount', LocalCount);
  end;
  FBetweenRounds := true;
  SendFormationOpen(Seed);
end;

procedure TScreenPartyPlayer.ToggleFormation;
var
  I: integer;
begin
  if FFormationId <> '' then
  begin
    CloseFormation;
    FLobbyOpen := true;
    SelectsS[SelectTeams].Visible := true;
    for I := 0 to High(SelectPlayers) do SelectsS[SelectPlayers[I]].Visible := true;
    UpdateInterface;
    PublishSeats(true);
    SetTextInput(Interactions[Interaction].Typ = iButton);
    RefreshFormationHint;
    Exit;
  end;
  if not RemoteBridgeIPC.PartyFormationSupported then Exit;
  CacheCurrentSetup;
  FLobbyOpen := false;
  PublishSeats(true);
  FBetweenRounds := false;
  SendFormationOpen(nil);
  if FFormationId = '' then
  begin
    FLobbyOpen := true;
    PublishSeats(true);
    Exit;
  end;
  SelectsS[SelectTeams].Visible := false;
  for I := 0 to High(SelectPlayers) do SelectsS[SelectPlayers[I]].Visible := false;
  UpdateFormationPreview;
  ShowClassicLegend(false);
  StopTextInput;
  RefreshFormationHint;
end;

procedure TScreenPartyPlayer.TransferFormation;
var
  People: TJSONData;
  Person, Packet: TJSONObject;
  I, StartIndex: integer;
  Current, Target: UTF8String;
begin
  if not Assigned(FFormationState) then Exit;
  People := FFormationState.Find('participants');
  if not (People is TJSONArray) or (People.Count < 2) then Exit;
  Current := FFormationState.Get('hostPlayerId', '');
  StartIndex := -1;
  for I := 0 to People.Count - 1 do
    if (People.Items[I] is TJSONObject) and
       (TJSONObject(People.Items[I]).Get('playerId', '') = Current) then StartIndex := I;
  for I := 1 to People.Count do
    if People.Items[(StartIndex + I) mod People.Count] is TJSONObject then
    begin
      Person := TJSONObject(People.Items[(StartIndex + I) mod People.Count]);
      Target := Person.Get('playerId', '');
      if (Target = '') or (Target = Current) or not Person.Get('connected', false) then Continue;
      Inc(FFormationSerial);
      Packet := TJSONObject.Create(['type', 'party.formation.transfer', 'lobbyId', FFormationId,
        'requestId', FFormationId + '-' + UIntToStr(FFormationSerial), 'targetPlayerId', Target]);
      try RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON); finally Packet.Free; end;
      Exit;
    end;
end;

procedure TScreenPartyPlayer.PublishSeats(Force: boolean);
var
  Roster: TPartyLobbyRoster;
  Seat: TPartyLobbySeat;
  Seats: TJSONArray;
  Packet: TJSONObject;
  Team, Singer, Seq, ConnectedPlayers, Index: integer;
  Connected, PhoneMic: boolean;
  RoomCode, Owner: UTF8String;
begin
  if not Assigned(RemoteBridgeIPC) then Exit;
  RemoteBridgeIPC.GetRoomStatus(Connected, RoomCode, Seq, ConnectedPlayers);

  Roster := nil;
  if FLobbyOpen then
    for Team := 0 to CountTeams + 1 do
      for Singer := 0 to CountPlayer[Team] do
      begin
        Index := Length(Roster);
        SetLength(Roster, Index + 1);
        Roster[Index].Team := Team;
        Roster[Index].Singer := Singer;
        Roster[Index].Name := Button[Team * 5 + Singer + 1].Text[0].Text;
        Roster[Index].TeamName := Button[Team * 5].Text[0].Text;
      end;
  if not FLobby.Update(Roster, FLobbyOpen, Connected, RoomCode, Seq, Force) then Exit;

  Packet := TJSONObject.Create(['type', 'party.seats', 'revision', FLobby.Revision]);
  try
    Seats := TJSONArray.Create;
    Packet.Add('seats', Seats);
    for Seat in Roster do
    begin
      FLobby.GetClaim(Seat.Team, Seat.Singer, Owner, PhoneMic);
      Seats.Add(TJSONObject.Create(['seatId', TPartyLobby.SeatId(Seat.Team, Seat.Singer),
        'name', Seat.Name, 'teamName', Seat.TeamName, 'playerId', Owner]));
    end;
    RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
  finally
    Packet.Free;
  end;
end;

function TScreenPartyPlayer.ClaimSeat(Claim: TJSONObject): string;
var
  Edit: TPartyLobbyNameEdit;
  Edits: TPartyLobbyNameEdits;
begin
  if not FLobbyOpen then Exit('lobby_closed');
  PublishSeats;
  Result := FLobby.Claim(Claim.Get('revision', -1), Claim.Get('seatId', ''),
    Claim.Get('playerId', ''), Claim.Get('displayName', ''), Claim.Get('phoneMic', false), Edits);
  if Result <> '' then Exit;
  for Edit in Edits do
    Button[Edit.Team * 5 + Edit.Singer + 1].Text[0].Text := Edit.Name;
  PublishSeats(true);
end;

function TScreenPartyPlayer.ImportFormation(Draft: TJSONObject): string;
var
  Candidate: TPartyGame;
  Options: TPartyModeOptions;
  Defaults, PublishedDefaults: TPartyOptionValues;
  BridgePlayers: TRemoteBridgePlayers;
  ConnectedPlayer: TRemoteBridgePlayer;
  TeamList, PublishedTeams, PublishedPeople, Players: TJSONData;
  TeamEntry, Person, KnownTeam, KnownPerson: TJSONObject;
  TeamId, PlayerId, TeamName, PlayerName: UTF8String;
  I, J, K, ExistingTeam, ExpectedCount, AddedCount: integer;
  ExistingMember: TParty_PlayerInfo;
  PhoneMic, ReactionsEnabled: boolean;
  UsedIds, UsedTeams: TStringList;
  function MatchEntry(Entries: TJSONData; const Key, Id: UTF8String): TJSONObject;
  var Index: integer;
  begin
    Result := nil;
    if not (Entries is TJSONArray) then Exit;
    for Index := 0 to Entries.Count - 1 do
      if (Entries.Items[Index] is TJSONObject) and
         (TJSONObject(Entries.Items[Index]).Get(Key, '') = Id) then
        Exit(TJSONObject(Entries.Items[Index]));
  end;
begin
  Result := 'stale_roster';
  if not Assigned(FFormationState) or
     (Draft.Get('revision', -1) <> FFormationState.Get('revision', -1) + 1) or
     (Draft.Get('hostPlayerId', '') <> FFormationState.Get('hostPlayerId', '')) then Exit;
  Options := FormationSettings(FBetweenRounds);
  if not ReadFormationDefaults(Draft.Find('roundDefaults'), Options, Defaults) or
     not ReadFormationDefaults(FFormationState.Find('roundDefaults'), Options, PublishedDefaults) or
     (Length(Defaults) <> Length(PublishedDefaults)) then Exit('invalid_round_options');
  for I := 0 to High(Defaults) do
    if Defaults[I] <> PublishedDefaults[I] then Exit('invalid_round_options');
  ReactionsEnabled := Party.ReactionsEnabled;
  if Length(Defaults) > 0 then
  begin
    ReactionsEnabled := Defaults[High(Defaults)] = 1;
    SetLength(Defaults, Length(Defaults) - 1);
  end;
  if not FormationRoomMatches or not RemoteBridgeIPC.PartyFormationPlayers(BridgePlayers) then Exit('host_unavailable');
  if FBetweenRounds and (not Party.CanEditRoster or not Draft.Get('betweenRounds', false)) then Exit('lobby_closed');
  PublishedTeams := FFormationState.Find('teams');
  PublishedPeople := FFormationState.Find('participants');
  TeamList := Draft.Find('teams');
  if not (TeamList is TJSONArray) or not (PublishedPeople is TJSONArray) or
     (TeamList.Count < Party_Teams_Min) or (TeamList.Count > IMaxPlayerCount) then Exit('invalid_roster');

  ExpectedCount := 0;
  for I := 0 to PublishedPeople.Count - 1 do
    if PublishedPeople.Items[I] is TJSONObject then
    begin
      Person := TJSONObject(PublishedPeople.Items[I]);
      if Person.Get('spectator', true) then Continue;
      if Person.Get('teamId', '') = '' then Exit('choose_teams');
      Inc(ExpectedCount);
    end;
  if ExpectedCount > IMaxPlayerCount * IMaxPlayerCount then Exit('invalid_roster');
  AddedCount := 0;
  Candidate := TPartyGame.Create;
  UsedIds := TStringList.Create;
  UsedTeams := TStringList.Create;
  try
    UsedIds.CaseSensitive := true;
    UsedTeams.CaseSensitive := true;
    Result := 'invalid_roster';
    for I := 0 to TeamList.Count - 1 do
    begin
      if not (TeamList.Items[I] is TJSONObject) then Exit;
      TeamEntry := TJSONObject(TeamList.Items[I]);
      TeamId := TeamEntry.Get('id', '');
      TeamName := TeamEntry.Get('name', '');
      if not FBetweenRounds then TeamName := Trim(TeamName);
      KnownTeam := MatchEntry(PublishedTeams, 'id', TeamId);
      if (TeamId = '') or not Assigned(KnownTeam) or (KnownTeam.Get('name', '') <> TeamName) or
         (TeamName = '') or (Length(TeamName) > 128) or (Pos(#0, TeamName) > 0) or
         (UsedTeams.IndexOf(TeamId) >= 0) then Exit;
      UsedTeams.Add(TeamId);
      Players := TeamEntry.Find('players');
      if not (Players is TJSONArray) or (Players.Count > IMaxPlayerCount) or
         (Candidate.AddTeam(TeamName) <> I) then Exit;
      Candidate.Teams[I].FormationId := TeamId;
      if FBetweenRounds then
      begin
        ExistingTeam := -1;
        for K := 0 to High(Party.Teams) do
          if Party.Teams[K].FormationId = TeamId then ExistingTeam := K;
        if (ExistingTeam < 0) or (Party.Teams[ExistingTeam].Name <> TeamName) then Exit;
        for ExistingMember in Party.Teams[ExistingTeam].Players do
          if ExistingMember.ParticipantId = '' then
            Candidate.AddPlayer(I, ExistingMember.Name, '', false);
      end;
      if (Length(Candidate.Teams[I].Players) + Players.Count < 1) or
         (Length(Candidate.Teams[I].Players) + Players.Count > IMaxPlayerCount) then Exit;
      for J := 0 to Players.Count - 1 do
      begin
        if not (Players.Items[J] is TJSONObject) then Exit;
        Person := TJSONObject(Players.Items[J]);
        PlayerId := Person.Get('playerId', '');
        KnownPerson := MatchEntry(PublishedPeople, 'playerId', PlayerId);
        if (PlayerId = '') or (UsedIds.IndexOf(PlayerId) >= 0) or not Assigned(KnownPerson) or
           (KnownPerson.Get('teamId', '') <> TeamId) or KnownPerson.Get('spectator', true) or
           not (Person.Find('phoneMic') is TJSONBoolean) then Exit;
        PhoneMic := Person.Get('phoneMic', false);
        if PhoneMic <> KnownPerson.Get('phoneMic', false) then Exit;
        PlayerName := '';
        for ConnectedPlayer in BridgePlayers do
          if ConnectedPlayer.Connected and (ConnectedPlayer.PlayerId = PlayerId) then
            PlayerName := ConnectedPlayer.Name;
        if PlayerName = '' then Exit('player_disconnected');
        if (PlayerName <> Person.Get('name', '')) or (Candidate.AddPlayer(I, PlayerName, PlayerId, PhoneMic) < 0) then Exit;
        UsedIds.Add(PlayerId);
        Inc(AddedCount);
      end;
    end;
    if AddedCount <> ExpectedCount then Exit;
    if FBetweenRounds then
    begin
      for ExistingTeam := 0 to High(Party.Teams) do
        if UsedTeams.IndexOf(Party.Teams[ExistingTeam].FormationId) < 0 then
          for ExistingMember in Party.Teams[ExistingTeam].Players do
            if ExistingMember.ParticipantId = '' then Exit;
      if not Party.RemainingRoundsAllow(Candidate) then Exit('round_roster_incompatible');
      FFormationOrganizer := Draft.Get('hostPlayerId', '');
      Party.ReactionsEnabled := ReactionsEnabled;
      Party.ReplaceCompletedRoster(Candidate.Teams);
      Exit('');
    end;
    Candidate.Modes := Party.Modes;
    if not Candidate.ModesAvailable then Exit('no_modes');
    FFormationOrganizer := Draft.Get('hostPlayerId', '');
    SetLength(Party.Teams, Length(Candidate.Teams));
    for K := 0 to High(Candidate.Teams) do Party.Teams[K] := Candidate.Teams[K];
    Party.FormationDefaults := Defaults;
    Party.ReactionsEnabled := ReactionsEnabled;
    if FinishParty(false) then Result := ''
    else
    begin
      Party.Clear;
      Result := 'no_modes';
    end;
  finally
    UsedTeams.Free;
    UsedIds.Free;
    Candidate.Free;
  end;
end;

function TScreenPartyPlayer.ReceiveFormation(MessageObject: TJSONObject): string;
var
  Kind: string;
begin
  Result := 'lobby_closed';
  if (FFormationId = '') or (MessageObject.Get('lobbyId', '') <> FFormationId) then Exit;
  if not FormationRoomMatches then
  begin
    CloseFormation;
    Exit;
  end;
  Kind := MessageObject.Get('type', '');
  if Kind = 'party.formation.ready' then Exit(ImportFormation(MessageObject));
  if Kind = 'party.formation.state' then
  begin
    if MessageObject.Get('status', '') = 'closed' then
    begin
      if FBetweenRounds then CloseFormation else ToggleFormation;
    end
    else if not Assigned(FFormationState) or
        (MessageObject.Get('revision', -1) >= FFormationState.Get('revision', -1)) then
    begin
      FreeAndNil(FFormationState);
      FFormationState := MessageObject.Clone as TJSONObject;
      if not FBetweenRounds then
      begin
        UpdateFormationPreview;
        RefreshFormationHint;
      end;
    end;
  end
  else if (Kind = 'party.formation.ack') and
      (MessageObject.Get('requestId', '') = FFormationId + '-open') and
      not MessageObject.Get('accepted', false) then
  begin
    if FBetweenRounds then CloseFormation else ToggleFormation;
    ScreenPopupError.ShowPopup(Language.Translate('PARTY_FORMATION_FAILED'));
  end;
  Result := '';
end;

function TScreenPartyPlayer.Draw: boolean;
begin
  if GetTickCount64 >= FLobbyCheckTick then
  begin
    FLobbyCheckTick := GetTickCount64 + 250;
    if FLobbyOpen then PublishSeats;
    RefreshFormationHint;
  end;
  Result := inherited Draw;
end;

procedure TScreenPartyPlayer.OnHide;
begin
  CloseFormation;
  FLobbyOpen := false;
  PublishSeats(true);
  StopTextInput;
  inherited;
end;

procedure TScreenPartyPlayer.OnShow;
var
  I:    integer;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyPlayer');

  if FCachedSetupValid then
  begin
    RestoreCachedSetup;
  end
  else
  begin
    for I := 0 to 2 do
      Num[I] := NoRepeatColors(Ini.TeamColor[I], I, 1);

    // Templates for Names Mod
    for I := 1 to 4 do
    begin
      if IsDefaultPlayerName(Ini.Name[I-1], I) then
        Button[I].Text[0].Text := IPlayerTranslated[I-1]
      else
        Button[I].Text[0].Text := Ini.Name[I-1];
    end;

    for I := 6 to 9 do
    begin
      if IsDefaultPlayerName(Ini.Name[I-2], I-1) then
        Button[I].Text[0].Text := IPlayerTranslated[I-2]
      else
        Button[I].Text[0].Text := Ini.Name[I-2];
    end;

    for I := 11 to 14 do
    begin
      if IsDefaultPlayerName(Ini.Name[I-3], I-2) then
        Button[I].Text[0].Text := IPlayerTranslated[I-3]
      else
        Button[I].Text[0].Text := Ini.Name[I-3];
    end;

    for I := 0 to 2 do
    begin
      if IsDefaultTeamName(Ini.NameTeam[I], I + 1) then
        Button[I * 5].Text[0].Text := ITeamTranslated[I]
      else
        Button[I * 5].Text[0].Text := Ini.NameTeam[I];
    end;
    // Templates for Names Mod end
  end;

  FFormationOrganizer := '';
  Party.Clear;
  FLobbyOpen := true;
  PublishSeats(true);

  SelectsS[SelectTeams].Visible := true;
  for I := 0 to High(SelectPlayers) do SelectsS[SelectPlayers[I]].Visible := true;
  UpdateInterface;
  RefreshFormationHint;
  SetTextInput((Interaction >= 0) and (Interaction <= High(Interactions)) and
      (Interactions[Interaction].Typ = iButton));
end;

function TScreenPartyPlayer.NoRepeatColors(ColorP:integer; Interaction:integer; Pos:integer):integer;
var
  Z:integer;
begin

  if (ColorP >= 10) then
    ColorP := NoRepeatColors(1, Interaction, Pos);

  if (ColorP <= 0) then
    ColorP := NoRepeatColors(9, Interaction, Pos);

  for Z := 0 to CountTeams + 1 do
  begin
    if Z <> Interaction then
    begin
     if (Num[Z] = ColorP) then
       ColorP := NoRepeatColors(ColorP + Pos, Interaction, Pos)
    end;
  end;

  Result := ColorP;

end;

procedure TScreenPartyPlayer.TeamColorButton(K: integer; Interact: integer);
var
  Col, DesCol: TRGB;
  I: integer;
begin

  Col := GetPlayerLightColor(K);
  DesCol := GetPlayerColor(K);

  for I := 0 to 4 do
  begin
    Button[Interact * 5 + I].SelectColR:= Col.R;
    Button[Interact * 5 + I].SelectColG:= Col.G;
    Button[Interact * 5 + I].SelectColB:= Col.B;

    Button[Interact * 5 + I].DeselectColR:= DesCol.R;
    Button[Interact * 5 + I].DeselectColG:= DesCol.G;
    Button[Interact * 5 + I].DeselectColB:= DesCol.B;
  end;

  SelectsS[Interact + 1].ColR := Col.R;
  SelectsS[Interact + 1].ColG := Col.G;
  SelectsS[Interact + 1].ColB := Col.B;

  SelectsS[Interact + 1].DColR := DesCol.R;
  SelectsS[Interact + 1].DColG := DesCol.G;
  SelectsS[Interact + 1].DColB := DesCol.B;

  SelectsS[Interact + 1].SBGColR := Col.R;
  SelectsS[Interact + 1].SBGColG := Col.G;
  SelectsS[Interact + 1].SBGColB := Col.B;

  SelectsS[Interact + 1].SBGDColR := DesCol.R;
  SelectsS[Interact + 1].SBGDColG := DesCol.G;
  SelectsS[Interact + 1].SBGDColB := DesCol.B;

  //Interaction := Interact;

  //CORRECT
  for I := 0 to 15 do
    InteractNext;

  for I := 0 to 15 do
    InteractPrev;

end;

// random permutation of player names according to Fisher-Yates
procedure TScreenPartyPlayer.ShuffleNames(var PlayerNames: array of UTF8String);
var
  I, J: Integer;
  tmp: UTF8String;
begin
  for I := Low(PlayerNames) to High(PlayerNames) do begin
    J := I + Random(Length(PlayerNames) - I + Low(PlayerNames));
    tmp := PlayerNames[J];
    PlayerNames[J] := PlayerNames[I];
    PlayerNames[I] := tmp;
  end;
end;

end.
