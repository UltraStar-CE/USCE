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
  UParty, UPartyConfiguredRules, UPartyOptions, UPartyLobby, UIni,
  UScreenSingController,
  UScreenPartyNewRound,
  UScreenPartyScore,
  UScreenPartyWin,
  UThemes,
  UShortcutKeys,
  sdl2,
  SysUtils;

const
  SetupTeamRows = 3;       // Team fields provided by the desktop setup theme.
  SetupPlayersPerTeam = 4;  // Player fields provided by the desktop setup theme.

type
  TDesktopPartySetup = record
    MemberCounts, TeamColors: array[0..IMaxPlayerCount-1] of integer;
    TeamNames: array[0..IMaxPlayerCount-1] of UTF8String;
    MemberNames: array[0..IMaxPlayerCount-1, 0..IMaxPlayerCount-1] of UTF8String;
  end;

  TScreenPartyPlayer = class(TMenu)
    private
      CountTeams: integer;
      CountPlayer: array [0..SetupTeamRows-1] of integer;
      FTeamPage, FMemberPage: integer;
      FSetup, FSetupBeforeEdit: TDesktopPartySetup;
      FLoadedTeamNames, FLoadedPlayerNames: array of UTF8String;
      FDesktopEdit, FRosterAppearancePending: boolean;
      FSetupForTicTacToe: boolean;
      FRegularTeamCount: integer;
      FTeamCountBeforeEdit, FTeamPageBeforeEdit, FMemberPageBeforeEdit: integer;
      FDesktopTeamSerial: QWord;

      SelectTeams:     cardinal;
      SelectPlayers: array [0..2] of cardinal;
      SelectTeamPage, SelectMemberPage: cardinal;
      FLobbyOpen: boolean;
      FLobbyCheckTick: QWord;
      FLobby: TPartyLobby;
      FSetupInitialized: boolean;
      FFormationId, FFormationRoom, FFormationOrganizer: UTF8String;
      FBetweenRounds: boolean;
      FEditRoundMics: boolean;
      FFormationState: TJSONObject;
      FPublishedFormationOptions: TPartyModeOptions;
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
      function DesktopRoster: TPartyLobbyRoster;
      procedure PublishSeats(Force: boolean = false);
      procedure InitializeSetup;
      procedure LoadSharedNames;
      procedure CaptureVisibleSetup;
      procedure UpdatePageSelectors;
      procedure SelectVisibleControl;
      procedure ShuffleRoster;
      procedure OpenDesktopRosterEdit;
      procedure FinishDesktopRosterEdit;
      procedure RefreshRosterColors;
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
      procedure ApplyRosterAppearance;
      procedure TransferFormation;
      procedure ToggleRosterEdit(PreferPhone: boolean = false; RoundMicsOnly: boolean = false);
      function DesktopRosterEditAvailable: boolean;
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

      procedure UpdateInterface;
      procedure UpdateParty;
      procedure SaveCurrentSetup;

  end;

const
  ID='ID_031';   //for help system

implementation

uses
  Classes,
  Math,
  UAvatars,
  UGraphic,
  UHelp,
  ULanguage,
  ULog,
  UMain,
  UPartyResultPresenter,
  UPartyTicTacToe,
  UScreenPartyOptions, URemoteBridgeIPC,
  USkins,
  UUnicodeUtils;

function IsDefaultPlayerName(const Name: UTF8String; Player: integer): boolean;
begin
  Result :=
    (Name = 'Player' + IntToStr(Player)) or
    (Name = 'Player ' + IntToStr(Player)) or
    ((Player <= Length(IPlayerTranslated)) and (Name = IPlayerTranslated[Player - 1])) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_PLAYER') + IntToStr(Player)) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_PLAYER') + ' ' + IntToStr(Player));
end;

function IsDefaultTeamName(const Name: UTF8String; Team: integer): boolean;
begin
  Result :=
    (Name = 'Team' + IntToStr(Team)) or
    (Name = 'Team ' + IntToStr(Team)) or
    ((Team <= Length(ITeamTranslated)) and (Name = ITeamTranslated[Team - 1])) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_TEAM') + IntToStr(Team)) or
    (Name = ULanguage.Language.Translate('OPTION_VALUE_TEAM') + ' ' + IntToStr(Team));
end;

procedure TScreenPartyPlayer.InitializeSetup;
var
  Team, Member, NameIndex: integer;
begin
  for Team := 0 to High(FSetup.TeamNames) do
  begin
    FSetup.MemberCounts[Team] := 1;
    FSetup.TeamColors[Team] := Ini.TeamColor[Team];
    FSetup.TeamNames[Team] := Language.Translate('OPTION_VALUE_TEAM') + ' ' + IntToStr(Team + 1);
    for Member := 0 to High(FSetup.MemberNames[Team]) do
    begin
      if Member < SetupPlayersPerTeam then
        NameIndex := Team * SetupPlayersPerTeam + Member
      else
        NameIndex := Length(FSetup.TeamNames) * SetupPlayersPerTeam +
          Team * (IMaxPlayerCount - SetupPlayersPerTeam) + Member - SetupPlayersPerTeam;
      FSetup.MemberNames[Team, Member] := Language.Translate('OPTION_VALUE_PLAYER') + ' ' + IntToStr(NameIndex + 1);
    end;
  end;
  FSetupInitialized := true;
end;

procedure TScreenPartyPlayer.LoadSharedNames;
var
  I: integer;
  Name: UTF8String;
  FirstLoad: boolean;

  procedure Refresh(var Draft, Previous: UTF8String; const Shared: UTF8String);
  begin
    if FirstLoad or (Draft = Previous) then Draft := Shared;
    Previous := Shared;
  end;
begin
  FirstLoad := Length(FLoadedPlayerNames) = 0;
  SetLength(FLoadedTeamNames, Length(Ini.NameTeam));
  for I := 0 to High(Ini.NameTeam) do
  begin
    Name := Ini.NameTeam[I];
    if IsDefaultTeamName(Ini.NameTeam[I], I + 1) then
      Name := Language.Translate('OPTION_VALUE_TEAM') + ' ' + IntToStr(I + 1);
    Refresh(FSetup.TeamNames[I], FLoadedTeamNames[I], Name);
  end;
  SetLength(FLoadedPlayerNames, Length(Ini.Name));
  for I := 0 to High(Ini.Name) do
  begin
    Name := Ini.Name[I];
    if IsDefaultPlayerName(Ini.Name[I], I + 1) then
      Name := Language.Translate('OPTION_VALUE_PLAYER') + ' ' + IntToStr(I + 1);
    Refresh(FSetup.MemberNames[I div SetupPlayersPerTeam, I mod SetupPlayersPerTeam], FLoadedPlayerNames[I], Name);
  end;
end;

procedure TScreenPartyPlayer.CaptureVisibleSetup;
var
  Row, Field, Team, Member, Base: integer;
begin
  if (FFormationId <> '') or not FSetupInitialized then Exit;
  for Row := 0 to SetupTeamRows - 1 do
  begin
    Team := FTeamPage * SetupTeamRows + Row;
    if Team >= CountTeams + Party_Teams_Min then Break;
    Base := Row * (SetupPlayersPerTeam + 1);
    FSetup.TeamNames[Team] := Button[Base].Text[0].Text;
    for Field := 0 to SetupPlayersPerTeam - 1 do
    begin
      Member := FMemberPage * SetupPlayersPerTeam + Field;
      if Member >= FSetup.MemberCounts[Team] then Break;
      FSetup.MemberNames[Team, Member] := Button[Base + Field + 1].Text[0].Text;
    end;
  end;
end;

procedure TScreenPartyPlayer.SaveCurrentSetup;
var
  I, Team, Member: integer;
begin
  CaptureVisibleSetup;
  for I := 0 to High(FLoadedTeamNames) do
  begin
    if FSetup.TeamNames[I] = FLoadedTeamNames[I] then Continue;
    if IsDefaultTeamName(FSetup.TeamNames[I], I + 1) then
      Ini.NameTeam[I] := 'Team' + IntToStr(I + 1)
    else
      Ini.NameTeam[I] := FSetup.TeamNames[I];
    FLoadedTeamNames[I] := FSetup.TeamNames[I];
  end;

  for I := 0 to High(FLoadedPlayerNames) do
  begin
    Team := I div SetupPlayersPerTeam;
    Member := I mod SetupPlayersPerTeam;
    if FSetup.MemberNames[Team, Member] = FLoadedPlayerNames[I] then Continue;
    if IsDefaultPlayerName(FSetup.MemberNames[Team, Member], I + 1) then
      Ini.Name[I] := 'Player' + IntToStr(I + 1)
    else
      Ini.Name[I] := FSetup.MemberNames[Team, Member];
    FLoadedPlayerNames[I] := FSetup.MemberNames[Team, Member];
  end;
end;

procedure TScreenPartyPlayer.UpdatePageSelectors;
var
  MaxTeamPages, MaxMemberPages, Team, MaxMembers, LastTeam: integer;
begin
  LastTeam := CountTeams + Party_Teams_Min - 1;
  MaxTeamPages := LastTeam div SetupTeamRows + 1;
  FTeamPage := Min(FTeamPage, MaxTeamPages - 1);
  if Length(SelectsS[SelectTeamPage].TextOptT) <> MaxTeamPages then
    UpdateSelectSlideOptions(SelectTeamPage, CreateNumericOptionArray(1, MaxTeamPages), FTeamPage)
  else
    SelectsS[SelectTeamPage].SelectedOption := FTeamPage;
  SelectsS[SelectTeamPage].Visible := MaxTeamPages > 1;

  MaxMembers := 1;
  for Team := FTeamPage * SetupTeamRows to Min(LastTeam, (FTeamPage + 1) * SetupTeamRows - 1) do
    MaxMembers := Max(MaxMembers, FSetup.MemberCounts[Team]);
  MaxMemberPages := (MaxMembers - 1) div SetupPlayersPerTeam + 1;
  FMemberPage := Min(FMemberPage, MaxMemberPages - 1);
  if Length(SelectsS[SelectMemberPage].TextOptT) <> MaxMemberPages then
    UpdateSelectSlideOptions(SelectMemberPage, CreateNumericOptionArray(1, MaxMemberPages), FMemberPage)
  else
    SelectsS[SelectMemberPage].SelectedOption := FMemberPage;
  SelectsS[SelectMemberPage].Visible := MaxMemberPages > 1;
end;

procedure TScreenPartyPlayer.SelectVisibleControl;
begin
  if (Interaction < 0) or (Interaction > High(Interactions)) then Interaction := 0;
  if not IsSelectable(Interaction) then InteractNext;
  SetTextInput(Interactions[Interaction].Typ = iButton);
end;

procedure TScreenPartyPlayer.UpdateInterface;
var
  Row, Field, Team, Member, Base, MinMembers: integer;
  HasTeam: boolean;
begin
  UpdatePageSelectors;
  SelectsS[SelectTeams].Visible := Party.SessionFormat <> pfTicTacToe;
  SelectsS[SelectTeams].SelectedOption := CountTeams;
  if FDesktopEdit then
    SelectsS[SelectTeams].Text.Text := Language.Translate('PARTY_SETUP_TEAM_SLOTS')
  else
    SelectsS[SelectTeams].Text.Text := Theme.PartyPlayer.SelectTeams.Text;
  MinMembers := Ord(not FDesktopEdit);
  for Row := 0 to SetupTeamRows - 1 do
  begin
    Team := FTeamPage * SetupTeamRows + Row;
    HasTeam := Team < CountTeams + Party_Teams_Min;
    Base := Row * (SetupPlayersPerTeam + 1);
    SelectsS[SelectPlayers[Row]].Visible := HasTeam;
    Button[Base].Visible := HasTeam;
    Button[Base].Selectable := not FDesktopEdit or (Team >= Length(Party.Teams));
    for Field := 0 to SetupPlayersPerTeam - 1 do
      Button[Base + Field + 1].Visible := false;
    if not HasTeam then Continue;

    CountPlayer[Row] := FSetup.MemberCounts[Team] - MinMembers;
    if Length(SelectsS[SelectPlayers[Row]].TextOptT) <> IMaxPlayerCount - MinMembers + 1 then
      UpdateSelectSlideOptions(SelectPlayers[Row], CreateNumericOptionArray(MinMembers, IMaxPlayerCount),
        CountPlayer[Row])
    else
      SelectsS[SelectPlayers[Row]].SelectedOption := CountPlayer[Row];
    with Button[Base] do
    begin
      Text[0].SingleLineWidth := PartyColumnTextWidth(Text[0], X + 8, X + W - 8);
      Text[0].Text := FSetup.TeamNames[Team];
    end;
    for Field := 0 to SetupPlayersPerTeam - 1 do
    begin
      Member := FMemberPage * SetupPlayersPerTeam + Field;
      if Member >= FSetup.MemberCounts[Team] then Break;
      with Button[Base + Field + 1] do
      begin
        Text[0].SingleLineWidth := PartyColumnTextWidth(Text[0], X + 8, X + W - 8);
        Text[0].Text := FSetup.MemberNames[Team, Member];
        Visible := true;
      end;
    end;
    TeamColorButton(FSetup.TeamColors[Team], Row);
  end;
  SelectVisibleControl;
end;

procedure TScreenPartyPlayer.ShuffleRoster;
var
  Roster: TPartyLobbyRoster;
  Seat: TPartyLobbySeat;
begin
  CaptureVisibleSetup;
  Roster := DesktopRoster;
  FLobby.ShuffleMembers(Roster);
  for Seat in Roster do FSetup.MemberNames[Seat.Team, Seat.Singer] := Seat.Name;
  UpdateInterface;
  if FLobbyOpen then PublishSeats;
end;

procedure TScreenPartyPlayer.UpdateParty;
var
    I, J, ActiveTeams: integer;
    Owner: UTF8String;
    PhoneMic: boolean;
    MissingName: boolean;
begin

  PublishSeats;
  MissingName := false;
  ActiveTeams := 0;
  for I := 0 to CountTeams + Party_Teams_Min - 1 do
  begin
    if FSetup.MemberCounts[I] = 0 then Continue;
    Inc(ActiveTeams);
    MissingName := MissingName or (Trim(FSetup.TeamNames[I]) = '');
    for J := 0 to FSetup.MemberCounts[I] - 1 do
      MissingName := MissingName or (Trim(FSetup.MemberNames[I, J]) = '');
  end;
  if MissingName then
  begin
    ScreenPopupError.ShowPopup(Language.Translate('PARTY_SETUP_EMPTY_NAME'));
    Exit;
  end;

  if FDesktopEdit then
  begin
    if ActiveTeams < Party_Teams_Min then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('PARTY_ROSTER_DESKTOP_MIN_TEAMS'));
      Exit;
    end;
    FinishDesktopRosterEdit;
    Exit;
  end;

  // add teams to party

  for I := 0 to CountTeams + Party_Teams_Min - 1 do
  begin
    Party.AddTeam(FSetup.TeamNames[I]);

    for J := 0 to FSetup.MemberCounts[I] - 1 do
    begin
      FLobby.GetClaim(I, J, Owner, PhoneMic);
      Party.AddPlayer(I, FSetup.MemberNames[I, J], Owner, PhoneMic);
    end;

  end;

  if not FinishParty(true) then
  begin
    ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_MODES_FOR_CURRENT_SETUP'));
    Party.Clear(true);
  end;
end;

procedure TScreenPartyPlayer.RefreshRosterColors;
var
  I: integer;
  Col: TRGB;
begin
  FRosterAppearancePending := false;
  for I := 0 to High(Party.Teams) do
  begin
    Ini.TeamColor[I] := Party.Teams[I].ColorIndex;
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
  LoadTeamsColors;
  Theme.ThemePartyLoad;
  ScreenSong.ColorizeJokers;
end;

procedure TScreenPartyPlayer.ApplyRosterAppearance;
begin
  // Keep the completed take alive until the host decides on individual scores.
  if not FRosterAppearancePending then Exit;
  RefreshRosterColors;
  PlayersPlay := Length(Party.Teams);
  FreeAndNil(ScreenSing);
  ScreenSing := TScreenSingController.Create;
end;


function TScreenPartyPlayer.FinishParty(ManualSetup: boolean): boolean;
var
  I, J: integer;
begin
  if not ManualSetup and (Party.SessionFormat = pfTicTacToe) then
  begin
    Party.FormationDefaults := Ini.LoadPartyRandomOptions(Party.FormationOptions, true);
    Result := Party.StartTicTacToe;
  end
  else Result := Party.ModesAvailable;
  if not Result then Exit;
  for I := 0 to High(Party.Teams) do
  begin
    if ManualSetup then Ini.TeamColor[I] := FSetup.TeamColors[I];
    Party.Teams[I].ColorIndex := Ini.TeamColor[I];
  end;
  Ini.SaveTeamColors;
  RefreshRosterColors;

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
  if not ManualSetup and (Party.SessionFormat = pfTicTacToe) then
    FadeTo(@ScreenPartyTicTacToe, SoundLib.Start)
  else FadeTo(@ScreenPartyRounds, SoundLib.Start);
end;

function TScreenPartyPlayer.ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean;
begin
  Result := inherited;
  if ((PressedKey = SDLK_F8) and ((ShortcutModState and KMOD_CTRL) <> 0) and
      not FDesktopEdit and (RemoteBridgeIPC.PartyFormationSupported or (FFormationId <> ''))) or
     ((PressedKey = SDLK_F9) and (FFormationId <> '')) then
  begin
    SuppressKey := true;
    Exit(true);
  end;
  // only suppress special keys for now
  if GetNameTemplateIndexFromKey(PressedKey) <> -1 then
    if (Interactions[Interaction].Typ = iButton) and (Button[Interactions[Interaction].Num].Selected) then
      SuppressKey := true
    else
      Result := false;
end;

function TScreenPartyPlayer.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
  var
    SDL_ModState:  word;
    Team, Row, Active, Step: integer;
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
  if (PressedKey = SDLK_F8) and ((ShortcutModState and KMOD_CTRL) <> 0) and
     not FDesktopEdit and (RemoteBridgeIPC.PartyFormationSupported or (FFormationId <> '')) then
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
    SDL_ModState := ShortcutModState and (KMOD_LSHIFT + KMOD_RSHIFT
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
        if FDesktopEdit then
        begin
          FadeTo(@ScreenPartyScore, SoundLib.Back);
          Exit;
        end;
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

    SDLK_UP, SDLK_DOWN:
      begin
        Active := Interactions[Interaction].Num;
        if (Interactions[Interaction].Typ = iButton) and
           (Active mod (SetupPlayersPerTeam + 1) = 0) and ((SDL_ModState and KMOD_CTRL) <> 0) then
        begin
          Row := Active div (SetupPlayersPerTeam + 1);
          Team := FTeamPage * SetupTeamRows + Row;
          if PressedKey = SDLK_UP then Step := 1 else Step := -1;
          FSetup.TeamColors[Team] := NoRepeatColors(FSetup.TeamColors[Team] + Step, Team, Step);
          TeamColorButton(FSetup.TeamColors[Team], Row);
        end
        else
        begin
          if PressedKey = SDLK_UP then InteractPrev else InteractNext;
          SelectVisibleControl;
        end;
      end;

    SDLK_LEFT, SDLK_RIGHT:
      if Interactions[Interaction].Typ = iSelectS then
      begin
        CaptureVisibleSetup;
        Active := Interactions[Interaction].Num;
        AudioPlayback.PlaySound(SoundLib.Option);
        if PressedKey = SDLK_LEFT then InteractDec else InteractInc;
        if FDesktopEdit and (Active = SelectTeams) then
          CountTeams := Max(CountTeams, Length(Party.Teams) - Party_Teams_Min);
        for Row := 0 to High(SelectPlayers) do
          if Active = SelectPlayers[Row] then
            FSetup.MemberCounts[FTeamPage * SetupTeamRows + Row] := CountPlayer[Row] + Ord(not FDesktopEdit);
        UpdateInterface;
      end;

    SDLK_R:
      if (SDL_ModState and KMOD_CTRL) <> 0 then
      begin
        AudioPlayback.PlaySound(SoundLib.Option);
        ShuffleRoster;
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
const
  PageLabelWidth = 108;
  PageValueWidth = 66;
  PageValueGap = 3;
  SlideGap = 12;
  PageSlidesWidth = 2 * (PageLabelWidth + PageValueWidth + PageValueGap + SlideGap);
var
  ButtonID: integer;
  I: integer;
  TeamOptions: TUTF8StringArray;
  PlayerOptions: TUTF8StringArray;
  TeamSlide, PageSlide: TThemeSelectSlide;
begin
  inherited Create;
  FLobby := TPartyLobby.Create;
  CountTeams := 2 - Party_Teams_Min;

  LoadFromTheme(Theme.PartyPlayer);
  FFormationHint := -1;
  FFormationBack := -1;
  for I := 0 to High(Theme.PartyPlayer.Text) do
  begin
    if Text[I].Text = Language.Translate('PARTY_PLAYER_DESC') then FFormationHint := I;
    if Text[I].Text = Language.Translate('SING_LEGEND_NAVIGATE') then FFormationBack := I;
  end;

  TeamOptions := CreateNumericOptionArray(Party_Teams_Min, IMaxPlayerCount);
  PlayerOptions := CreateNumericOptionArray(1, IMaxPlayerCount);

  TeamSlide := Theme.PartyPlayer.SelectTeams;
  TeamSlide.oneItemOnly := true;
  TeamSlide.showArrows := true;
  TeamSlide.SBGW := 80;
  // Reserve room on this row for both paging selectors in every theme.
  if TeamSlide.X + TeamSlide.W + TeamSlide.SkipX + TeamSlide.SBGW +
    PageSlidesWidth > RenderW - 24 then
    TeamSlide.SkipX := Min(TeamSlide.SkipX, SlideGap);
  TeamSlide.W := Min(TeamSlide.W, RenderW - 24 - TeamSlide.X - TeamSlide.SkipX -
    TeamSlide.SBGW - PageSlidesWidth);
  SelectTeams := AddSelectSlide(TeamSlide, CountTeams, TeamOptions);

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

  PageSlide := TeamSlide;
  PageSlide.X := TeamSlide.X + TeamSlide.W + TeamSlide.SkipX + TeamSlide.SBGW + SlideGap;
  PageSlide.W := PageLabelWidth;
  PageSlide.SBGW := PageValueWidth;
  PageSlide.SkipX := PageValueGap;
  PageSlide.TextSize := 16;
  PageSlide.Text := Language.Translate('PARTY_SETUP_TEAM_PAGE');
  SelectTeamPage := AddSelectSlide(PageSlide, FTeamPage, ['1']);
  Inc(PageSlide.X, PageSlide.W + PageSlide.SkipX + PageSlide.SBGW + SlideGap);
  PageSlide.Text := Language.Translate('PARTY_SETUP_MEMBER_PAGE');
  SelectMemberPage := AddSelectSlide(PageSlide, FMemberPage, ['1']);

  Interaction := 0;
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
  if FFormationId <> '' then
  begin
    RemoteBridgeIPC.GetRoomStatus(Connected, RoomCode, Seq, Count);
    if Connected and (RoomCode <> FFormationRoom) then
    begin
      ToggleFormation;
      Exit;
    end;
  end;
  if FFormationHint < 0 then Exit;
  if FFormationId = '' then
  begin
    if FDesktopEdit then TextKey := 'PARTY_ROSTER_DESKTOP_EDIT'
    else if RemoteBridgeIPC.PartyFormationSupported then TextKey := 'PARTY_FORMATION_HINT'
    else TextKey := 'PARTY_PLAYER_DESC';
    Text[FFormationHint].Text := Language.Translate(TextKey);
    Exit;
  end;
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
  RestoreDesktop: boolean;
begin
  if FFormationId = '' then Exit;
  RestoreDesktop := not FBetweenRounds;
  Packet := TJSONObject.Create(['type', 'party.formation.close', 'lobbyId', FFormationId,
    'requestId', FFormationId + '-close']);
  try RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON); finally Packet.Free; end;
  FFormationId := '';
  FBetweenRounds := false;
  FEditRoundMics := false;
  FFormationRoom := '';
  FreeAndNil(FFormationState);
  FPublishedFormationOptions := nil;
  if RestoreDesktop then
  begin
    UpdateInterface;
    ShowClassicLegend(true);
  end;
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

const
  FormationSessionOptionCount = 2;
  FormationHighscoresKey = 'individual_highscores';

function FormationSettings(BetweenRounds: boolean): TPartyModeOptions;
var
  OriginalCount, I: integer;
  Values: TPartyOptionValues;
begin
  Result := nil;
  if not BetweenRounds and (Party.SessionFormat = pfRegular) then
  begin
    Result := RandomPartySchema(Party.FormationOptions);
    Values := Ini.LoadPartyRandomOptions(Result);
    for I := 0 to High(Result) do Result[I].DefaultValue := Values[I];
  end;
  OriginalCount := Length(Result);
  SetLength(Result, OriginalCount + FormationSessionOptionCount);
  with Result[OriginalCount] do
  begin
    Key := 'audience_reactions';
    LabelText := 'PARTY_OPTION_AUDIENCE_REACTIONS';
    Values := TPartyOptionValues.Create(0, 1);
    ValueLabels := TPartyOptionLabels.Create('OPTION_VALUE_OFF', 'OPTION_VALUE_ON');
    DefaultValue := Ord(Party.ReactionsEnabled);
  end;
  with Result[OriginalCount + 1] do
  begin
    Key := FormationHighscoresKey;
    LabelText := 'PARTY_HIGHSCORES';
    Values := TPartyOptionValues.Create(0, 1, 2, PartyHighscoreAsk);
    ValueLabels := TPartyOptionLabels.Create('PARTY_HIGHSCORES_NOTHING',
      'PARTY_HIGHSCORES_DUELS', 'PARTY_HIGHSCORES_FULL', 'PARTY_HIGHSCORES_ASK');
    DefaultValue := Party.HighscorePolicy;
  end;
end;

function FormationSchema(Options: TPartyModeOptions): TJSONObject;
var
  Entries, Choices: TJSONArray;
  Entry: TJSONObject;
  Option: TPartyModeOption;
  I, J: integer;
  Caption: UTF8String;
begin
  Entries := TJSONArray.Create;
  Result := TJSONObject.Create(['label', Language.Translate('PARTY_HOST_SETTINGS'),
    'options', Entries]);
  for J := 0 to High(Options) do
  begin
    if not Ini.PartyCanEdit(PartyOptionGroup(Options, J)) then Continue;
    Option := Options[J];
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
  I, ReadCount: integer;
begin
  Settings := nil;
  if (Value <> nil) and not (Value is TJSONObject) then Exit(false);
  ReadCount := 0;
  SetLength(Settings, Length(Options));
  for I := 0 to High(Options) do
  begin
    if not Ini.PartyCanEdit(PartyOptionGroup(Options, I)) then
    begin
      Settings[I] := Options[I].DefaultValue;
      Continue;
    end;
    if Value = nil then Exit(false);
    Item := TJSONObject(Value).Find(Options[I].Key);
    if (Item = nil) and (Options[I].Key = FormationHighscoresKey) then
    begin
      Settings[I] := Options[I].DefaultValue;
      Continue;
    end;
    if not (Item is TJSONIntegerNumber) then Exit(false);
    Inc(ReadCount);
    Settings[I] := Item.AsInteger;
    if PartyOptionIndex(Options[I], Settings[I]) < 0 then Exit(false);
  end;
  if (Value <> nil) and (ReadCount <> Value.Count) then Exit(false);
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
  Connected: boolean;
  Revision, Players, MinTeams, MaxTeams: integer;
begin
  RemoteBridgeIPC.GetRoomStatus(Connected, FFormationRoom, Revision, Players);
  if not Connected or (FFormationRoom = '') then
  begin
    Seed.Free;
    Exit;
  end;
  Inc(FFormationSerial);
  FFormationId := 'formation-' + IntToHex(GetTickCount64, 1) + '-' + UIntToStr(FFormationSerial);
  if Party.SessionFormat = pfTicTacToe then
  begin
    MinTeams := TicTacToeTeamCount;
    MaxTeams := TicTacToeTeamCount;
  end
  else
  begin
    MinTeams := Party_Teams_Min;
    MaxTeams := IMaxPlayerCount;
  end;
  Packet := TJSONObject.Create(['type', 'party.formation.open', 'lobbyId', FFormationId,
    'requestId', FFormationId + '-open', 'minTeams', MinTeams,
    'maxTeams', MaxTeams, 'formTeamsTogether', true,
    'maxPlayersPerTeam', IMaxPlayerCount, 'maxParticipants', IMaxPlayerCount * IMaxPlayerCount]);
  try
    FPublishedFormationOptions := nil;
    if not FEditRoundMics then FPublishedFormationOptions := FormationSettings(Assigned(Seed));
    if Length(FPublishedFormationOptions) > 0 then
    begin
      Packet.Add('roundSchema', FormationSchema(FPublishedFormationOptions));
      if Packet.Objects['roundSchema'].Arrays['options'].Count = 0 then
        Packet.Delete('roundSchema');
    end;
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

function TScreenPartyPlayer.DesktopRosterEditAvailable: boolean;
var
  Team: TParty_TeamInfo;
  Member: TParty_PlayerInfo;
begin
  if not Party.CanEditRoster then Exit(false);
  for Team in Party.Teams do
    for Member in Team.Players do
      if Member.ParticipantId <> '' then Exit(false);
  Result := true;
end;

procedure TScreenPartyPlayer.OpenDesktopRosterEdit;
var
  Team, Member: integer;
begin
  FSetupBeforeEdit := FSetup;
  FTeamCountBeforeEdit := CountTeams;
  FTeamPageBeforeEdit := FTeamPage;
  FMemberPageBeforeEdit := FMemberPage;
  CountTeams := Length(Party.Teams) - Party_Teams_Min;
  FTeamPage := 0;
  FMemberPage := 0;
  for Team := Length(Party.Teams) to High(FSetup.MemberCounts) do FSetup.MemberCounts[Team] := 0;
  for Team := 0 to High(Party.Teams) do
  begin
    FSetup.TeamNames[Team] := Party.Teams[Team].Name;
    FSetup.TeamColors[Team] := Party.Teams[Team].ColorIndex;
    FSetup.MemberCounts[Team] := Length(Party.Teams[Team].Players);
    for Member := 0 to High(Party.Teams[Team].Players) do
      FSetup.MemberNames[Team, Member] := Party.Teams[Team].Players[Member].Name;
  end;
  FDesktopEdit := true;
  FadeTo(@ScreenPartyPlayer, SoundLib.Option);
end;

procedure TScreenPartyPlayer.FinishDesktopRosterEdit;
var
  Candidate: TPartyGame;
  Team, Member, Index, OldMember: integer;
  Matched: array[0..IMaxPlayerCount-1] of boolean;
begin
  if not DesktopRosterEditAvailable then Exit;
  Candidate := TPartyGame.Create;
  try
    for Team := 0 to CountTeams + Party_Teams_Min - 1 do
    begin
      if FSetup.MemberCounts[Team] = 0 then Continue;
      Index := Candidate.AddTeam(FSetup.TeamNames[Team]);
      Candidate.Teams[Index].ColorIndex := FSetup.TeamColors[Team];
      if Team <= High(Party.Teams) then
        Candidate.Teams[Index].FormationId := Party.Teams[Team].FormationId
      else
      begin
        Inc(FDesktopTeamSerial);
        Candidate.Teams[Index].FormationId := 'desktop-' + UIntToStr(FDesktopTeamSerial);
      end;
      FillChar(Matched, SizeOf(Matched), 0);
      SetLength(Candidate.Teams[Index].Players, FSetup.MemberCounts[Team]);
      for Member := 0 to High(Candidate.Teams[Index].Players) do
        with Candidate.Teams[Index].Players[Member] do
        begin
          Name := FSetup.MemberNames[Team, Member];
          if Team > High(Party.Teams) then Continue;
          for OldMember := 0 to High(Party.Teams[Team].Players) do
            if not Matched[OldMember] and (Party.Teams[Team].Players[OldMember].Name = Name) then
            begin
              TimesPlayed := Party.Teams[Team].Players[OldMember].TimesPlayed;
              Matched[OldMember] := true;
              Break;
            end;
        end;
    end;
    if not Party.RemainingRoundsAllow(Candidate) then
    begin
      ScreenPopupError.ShowPopup(Language.Translate('PARTY_ROSTER_DESKTOP_INCOMPATIBLE'));
      Exit;
    end;
    Party.ReplaceCompletedRoster(Candidate.Teams);
    FRosterAppearancePending := true;
    // The phone editor matches local placeholders by slot. The desktop editor knows their names.
    for Team := 0 to High(Party.Teams) do
      for Member := 0 to High(Party.Teams[Team].Players) do
        Party.Teams[Team].Players[Member].TimesPlayed := Candidate.Teams[Team].Players[Member].TimesPlayed;
    FadeTo(@ScreenPartyScore, SoundLib.Option);
  finally
    Candidate.Free;
  end;
end;

procedure TScreenPartyPlayer.ToggleRosterEdit(PreferPhone, RoundMicsOnly: boolean);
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
  if not RoundMicsOnly and not PreferPhone and DesktopRosterEditAvailable then
  begin
    OpenDesktopRosterEdit;
    Exit;
  end;
  if not RemoteBridgeIPC.PartyRosterEditSupported then Exit;
  if RoundMicsOnly then
  begin
    if not Party.CanEditRoundMics then Exit;
  end
  else if not Party.CanEditRoster then Exit;
  TeamList := TJSONArray.Create;
  Seed := TJSONObject.Create(['teams', TeamList, 'organizer', FFormationOrganizer,
    'allowNewTeams', not RoundMicsOnly]);
  if RoundMicsOnly then Seed.Add('micOnly', true);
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
  FEditRoundMics := RoundMicsOnly;
  SendFormationOpen(Seed);
  if FFormationId = '' then
  begin
    FBetweenRounds := false;
    FEditRoundMics := false;
  end;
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
  CaptureVisibleSetup;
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
  SelectsS[SelectTeamPage].Visible := false;
  SelectsS[SelectMemberPage].Visible := false;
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

function TScreenPartyPlayer.DesktopRoster: TPartyLobbyRoster;
var
  Team, Singer, Index: integer;
begin
  Result := nil;
  for Team := 0 to CountTeams + Party_Teams_Min - 1 do
    for Singer := 0 to FSetup.MemberCounts[Team] - 1 do
    begin
      Index := Length(Result);
      SetLength(Result, Index + 1);
      Result[Index].Team := Team;
      Result[Index].Singer := Singer;
      Result[Index].Name := FSetup.MemberNames[Team, Singer];
      Result[Index].TeamName := FSetup.TeamNames[Team];
    end;
end;

procedure TScreenPartyPlayer.PublishSeats(Force: boolean);
var
  Roster: TPartyLobbyRoster;
  Seat: TPartyLobbySeat;
  Seats: TJSONArray;
  Packet: TJSONObject;
  Seq, ConnectedPlayers: integer;
  Connected, PhoneMic: boolean;
  RoomCode, Owner: UTF8String;
begin
  CaptureVisibleSetup;
  if not Assigned(RemoteBridgeIPC) then Exit;
  RemoteBridgeIPC.GetRoomStatus(Connected, RoomCode, Seq, ConnectedPlayers);

  Roster := nil;
  if FLobbyOpen then Roster := DesktopRoster;
  if not FLobby.Update(Roster, FLobbyOpen, Connected, RoomCode, Seq, Force) then Exit;

  Packet := TJSONObject.Create(['type', 'party.seats', 'revision', FLobby.Revision]);
  try
    Seats := TJSONArray.Create;
    Packet.Add('seats', Seats);
    for Seat in Roster do
    begin
      FLobby.GetClaim(Seat.Team, Seat.Singer, Owner, PhoneMic);
      Seats.Add(TJSONObject.Create(['seatId', TPartyLobby.SeatId(Seat.Team, Seat.Singer),
        'name', Seat.Name, 'teamName', Seat.TeamName, 'playerId', Owner, 'phoneMic', PhoneMic]));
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
  Row, Field: integer;
begin
  if not FLobbyOpen then Exit('lobby_closed');
  PublishSeats;
  Result := FLobby.Claim(Claim.Get('revision', -1), Claim.Get('seatId', ''),
    Claim.Get('playerId', ''), Claim.Get('displayName', ''), Claim.Get('phoneMic', false), Edits);
  if Result <> '' then Exit;
  for Edit in Edits do
  begin
    FSetup.MemberNames[Edit.Team, Edit.Singer] := Edit.Name;
    Row := Edit.Team - FTeamPage * SetupTeamRows;
    Field := Edit.Singer - FMemberPage * SetupPlayersPerTeam;
    if (Row >= 0) and (Row < SetupTeamRows) and (Field >= 0) and (Field < SetupPlayersPerTeam) then
      Button[Row * (SetupPlayersPerTeam + 1) + Field + 1].Text[0].Text := Edit.Name;
  end;
  PublishSeats(true);
end;

function TScreenPartyPlayer.ImportFormation(Draft: TJSONObject): string;
var
  Candidate: TPartyGame;
  HistoricalTeams: TPartyTeams;
  HistoricalTeam: TParty_TeamInfo;
  Defaults, PublishedDefaults: TPartyOptionValues;
  BridgePlayers: TRemoteBridgePlayers;
  ConnectedPlayer: TRemoteBridgePlayer;
  TeamList, PublishedTeams, PublishedPeople, Players, DraftDefaults: TJSONData;
  TeamEntry, Person, KnownTeam, KnownPerson: TJSONObject;
  TeamId, PlayerId, TeamName, PlayerName: UTF8String;
  I, J, K, ExistingTeam, ExpectedCount, AddedCount, IndividualPolicy: integer;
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
  DraftDefaults := Draft.Find('roundDefaults');
  if not ReadFormationDefaults(DraftDefaults, FPublishedFormationOptions, Defaults) or
     not ReadFormationDefaults(FFormationState.Find('roundDefaults'), FPublishedFormationOptions, PublishedDefaults) or
     (Length(Defaults) <> Length(PublishedDefaults)) then Exit('invalid_round_options');
  for I := 0 to High(Defaults) do
    if Defaults[I] <> PublishedDefaults[I] then Exit('invalid_round_options');
  ReactionsEnabled := Party.ReactionsEnabled;
  IndividualPolicy := -1;
  if Length(Defaults) > 0 then
  begin
    ReactionsEnabled := Defaults[High(Defaults) - 1] = 1;
    if Assigned(DraftDefaults) and Assigned(TJSONObject(DraftDefaults).Find(FormationHighscoresKey)) then
      IndividualPolicy := Defaults[High(Defaults)];
    SetLength(Defaults, Length(Defaults) - FormationSessionOptionCount);
  end;
  if not FormationRoomMatches or not RemoteBridgeIPC.PartyFormationPlayers(BridgePlayers) then Exit('host_unavailable');
  if FBetweenRounds then
  begin
    if not Draft.Get('betweenRounds', false) then Exit('lobby_closed');
    if FEditRoundMics then
    begin
      if not Party.CanEditRoundMics then Exit('lobby_closed');
    end
    else if not Party.CanEditRoster then Exit('lobby_closed');
  end;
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
  if FBetweenRounds then HistoricalTeams := Party.StandingsTeams;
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
        if ExistingTeam >= 0 then
        begin
          if Party.Teams[ExistingTeam].Name <> TeamName then Exit;
          for ExistingMember in Party.Teams[ExistingTeam].Players do
            if ExistingMember.ParticipantId = '' then
              Candidate.AddPlayer(I, ExistingMember.Name, '', false);
        end
        else
          for HistoricalTeam in HistoricalTeams do
            if HistoricalTeam.FormationId = TeamId then Exit;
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
    if FEditRoundMics then
    begin
      if not Party.ApplyRoundMics(Candidate.Teams) then Exit('invalid_roster');
      Exit('');
    end;
    if FBetweenRounds then
    begin
      for ExistingTeam := 0 to High(Party.Teams) do
        if UsedTeams.IndexOf(Party.Teams[ExistingTeam].FormationId) < 0 then
          for ExistingMember in Party.Teams[ExistingTeam].Players do
            if ExistingMember.ParticipantId = '' then Exit;
      if not Party.RemainingRoundsAllow(Candidate) then Exit('round_roster_incompatible');
      FFormationOrganizer := Draft.Get('hostPlayerId', '');
      Party.ReactionsEnabled := ReactionsEnabled;
      Party.SetHostedHighscorePolicy(IndividualPolicy);
      Party.ReplaceCompletedRoster(Candidate.Teams);
      FRosterAppearancePending := true;
      Exit('');
    end;
    Candidate.Modes := Party.Modes;
    if not Candidate.ModesAvailable then Exit('no_modes');
    FFormationOrganizer := Draft.Get('hostPlayerId', '');
    SetLength(Party.Teams, Length(Candidate.Teams));
    for K := 0 to High(Candidate.Teams) do Party.Teams[K] := Candidate.Teams[K];
    Party.FormationDefaults := Defaults;
    Party.ReactionsEnabled := ReactionsEnabled;
    Party.SetHostedHighscorePolicy(IndividualPolicy);
    if FinishParty(false) then
    begin
      if Party.SessionFormat = pfRegular then
        Ini.SavePartyRandomOptions(Party.FormationOptions, Defaults);
      Result := '';
    end
    else
    begin
      Party.Clear(true);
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
    if FBetweenRounds then CloseFormation else ToggleFormation;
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
  CaptureVisibleSetup;
  CloseFormation;
  FLobbyOpen := false;
  PublishSeats(true);
  StopTextInput;
  if FDesktopEdit then
  begin
    FSetup := FSetupBeforeEdit;
    FSetupBeforeEdit := Default(TDesktopPartySetup);
    CountTeams := FTeamCountBeforeEdit;
    FTeamPage := FTeamPageBeforeEdit;
    FMemberPage := FMemberPageBeforeEdit;
    FDesktopEdit := false;
  end;
  inherited;
end;

procedure TScreenPartyPlayer.OnShow;
begin
  inherited;
  RemoteBridgeIPC.SendGameState('party_lobby', 0, 0);

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyPlayer');

  if not FSetupInitialized then InitializeSetup;
  FLobbyOpen := not FDesktopEdit;
  if FLobbyOpen then
  begin
    LoadSharedNames;
    FFormationOrganizer := '';
    Party.Clear(true);
    if Party.SessionFormat = pfTicTacToe then
    begin
      if not FSetupForTicTacToe then FRegularTeamCount := CountTeams;
      FSetupForTicTacToe := true;
      CountTeams := TicTacToeTeamCount - Party_Teams_Min;
    end
    else if FSetupForTicTacToe then
    begin
      FSetupForTicTacToe := false;
      CountTeams := FRegularTeamCount;
    end;
  end;
  UpdateInterface;
  PublishSeats(true);
  RefreshFormationHint;
end;

function TScreenPartyPlayer.NoRepeatColors(ColorP, Interaction, Pos: integer): integer;
var
  Team, ColorCount: integer;
  Available: boolean;
begin
  ColorCount := GetPlayerColorOptionCount;
  Result := ColorP;
  repeat
    if Result > ColorCount then Result := 1;
    if Result < 1 then Result := ColorCount;
    Available := true;
    for Team := 0 to CountTeams + Party_Teams_Min - 1 do
      if (Team <> Interaction) and (FSetup.TeamColors[Team] = Result) then
      begin
        Available := false;
        Break;
      end;
    if not Available then Inc(Result, Pos);
  until Available;
end;

procedure TScreenPartyPlayer.TeamColorButton(K: integer; Interact: integer);
var
  Col, DesCol: TRGB;
  I, Base: integer;
begin

  Col := GetPlayerLightColor(K);
  DesCol := GetPlayerColor(K);

  Base := Interact * (SetupPlayersPerTeam + 1);
  for I := Base to Base + SetupPlayersPerTeam do
  begin
    Button[I].SelectColR := Col.R;
    Button[I].SelectColG := Col.G;
    Button[I].SelectColB := Col.B;

    Button[I].DeselectColR := DesCol.R;
    Button[I].DeselectColG := DesCol.G;
    Button[I].DeselectColB := DesCol.B;
    Button[I].Selected := Button[I].Selected;
  end;

  with SelectsS[SelectPlayers[Interact]] do
  begin
    ColR := Col.R;
    ColG := Col.G;
    ColB := Col.B;
    DColR := DesCol.R;
    DColG := DesCol.G;
    DColB := DesCol.B;
    SBGColR := Col.R;
    SBGColG := Col.G;
    SBGColB := Col.B;
    SBGDColR := DesCol.R;
    SBGDColG := DesCol.G;
    SBGDColB := DesCol.B;
    Selected := Selected;
  end;
end;

end.
