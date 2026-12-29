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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenPartyScore.pas $
 * $Id: UScreenPartyScore.pas 2654 2010-10-10 11:46:53Z b_krueger $
 *}

unit UScreenPartyScore;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplay,
  UMenu,
  UMusic,
  URenderer,
  UThemes,
  sdl2,
  SysUtils;

type
  TScreenPartyScore = class(TMenu)
    private
      FirstTeam: integer;
      Voting: boolean;
      FResumingDesktopRoster: boolean;
      FRosterAvailability: string;
      FRosterHint, FAudienceHint, FContinueText, FContinueKey: integer;
      FRoundBreakdown: array[0..2] of integer;
      FBarReflection, FBackgroundReflection: array[0..2] of boolean;
      procedure ShowTeamPage;
      procedure ContinueRound;
      procedure PublishRosterAvailability(const Status: string);
    public
      TextScoreTeam:    array[0..2] of integer;
      TextRoundPoints:  array[0..2] of integer;
      TextNameTeam, StaticTeam, StaticTeamBG, StaticTeamDeco: array[0..2] of cardinal;
      TextWinner:        cardinal;
      WinnerCaption: integer;

      DecoTex:          array[0..2] of TTexture;

      constructor Create; override;
      destructor Destroy; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;
      function Draw: boolean; override;
      function OpenRosterForLateJoin: boolean;
  end;

const
  ID='ID_034';   //for help system

implementation

uses
  Math, fpjson,
  UGraphic,
  UHelp,
  ULanguage,
  ULog,
  UMain,
  UParty, UPartyAudience, UPartyResultPresenter, UPartyRoundResults, URemoteBridgeIPC,
  USkins,
  USong,
  UUnicodeUtils;

procedure OnPartyIndividualScoreDecision(Save: boolean; Data: Pointer);
begin
  ScreenSing.DecideIndividualSave(Save);
  TScreenPartyScore(Data).ContinueRound;
end;

procedure TScreenPartyScore.ContinueRound;
begin
  if Voting or AudienceOpen or ScreenPopupCheck.Visible or
     (ScreenPartyPlayer.RosterEditOpen and not ScreenPartyPlayer.RosterEditReady) then Exit;
  ScreenPartyPlayer.ApplyRosterAppearance;
  AudioPlayback.PlaySound(SoundLib.Start);
  if Party.SessionFormat = pfTicTacToe then
  begin
    FadeTo(@ScreenPartyTicTacToe);
    Exit;
  end;
  Party.NextRound;
  if Party.GameFinished then FadeTo(@ScreenPartyWin)
  else FadeTo(@ScreenPartyNewRound);
end;

function TScreenPartyScore.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var
  PreferPhone: boolean;
begin
  Result := true;
  if (PressedDown) then
  begin // Key Down
    if not Repeated and (PressedKey = SDLK_F8) and not AudienceOpen and Party.CanEditRoster then
    begin
      if AudienceOpen then Exit;
      PreferPhone := (SDL_GetModState and KMOD_SHIFT) <> 0;
      FResumingDesktopRoster := not PreferPhone and not ScreenPartyPlayer.RosterEditOpen and
        ScreenPartyPlayer.DesktopRosterEditAvailable;
      ScreenPartyPlayer.ToggleRosterEdit(PreferPhone);
      Exit;
    end;
    if ScreenPartyPlayer.RosterEditOpen then
    begin
      if not Repeated and (PressedKey = SDLK_F9) then ScreenPartyPlayer.TransferFormation;
      if (PressedKey = SDLK_ESCAPE) or (PressedKey = SDLK_BACKSPACE) then
      begin
        ScreenPartyPlayer.CloseFormation;
        Exit;
      end;
      if (PressedKey = SDLK_RETURN) and not ScreenPartyPlayer.RosterEditReady then Exit;
    end;
    if (PressedKey = SDLK_LEFT) or (PressedKey = SDLK_RIGHT) then
    begin
      if (PressedKey = SDLK_LEFT) and (FirstTeam >= 3) then Dec(FirstTeam, 3)
      else if (PressedKey = SDLK_RIGHT) and (FirstTeam + 3 < Length(Party.RoundTeams)) then Inc(FirstTeam, 3)
      else Exit;
      ShowTeamPage;
      Exit;
    end;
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
      SDLK_BACKSPACE,
      SDLK_RETURN:
        begin
          if Voting or AudienceOpen or ScreenPopupCheck.Visible then Exit;
          if ScreenSing.IndividualSavePending then
          begin
            if not Repeated then
              ScreenPopupCheck.ShowPopup('PARTY_HIGHSCORES_PROMPT', OnPartyIndividualScoreDecision,
                Pointer(Self), false);
          end
          else ContinueRound;
        end;
      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;
    end;
  end;
end;

constructor TScreenPartyScore.Create;
var
  CaptionIndex, TextOffset, StaticOffset: integer;
  Team: integer;
  HintStyle, BreakdownStyle: TThemeText;

  function LoadDecoration(const TextureName, ColorName: string; TextureType: TTextureType): TTexture;
  var
    R, G, B: real;
    Color: integer;
  begin
    LoadColor(R, G, B, ColorName);
    Color := $10000 * Round(R * 255) + $100 * Round(G * 255) + Round(B * 255);
    Result := Renderer.LoadTexture(Skin.GetTextureFileName(TextureName), TextureType, Color);
    if Assigned(Result) then
    begin
      Result.ColR := R;
      Result.ColG := G;
      Result.ColB := B;
    end;
  end;

begin
  inherited Create;

  TextScoreTeam[0] := AddText(Theme.PartyScore.TextScoreTeam1);
  TextScoreTeam[1] := AddText(Theme.PartyScore.TextScoreTeam2);
  TextScoreTeam[2] := AddText(Theme.PartyScore.TextScoreTeam3);
  for Team := 0 to High(TextRoundPoints) do
  begin
    TextRoundPoints[Team] := -1;
    if Theme.PartyScore.RoundPointsEnabled[Team] then
      TextRoundPoints[Team] := AddText(Theme.PartyScore.RoundPoints[Team]);
  end;
  TextNameTeam[0] := AddText (Theme.PartyScore.TextNameTeam1);
  TextNameTeam[1] := AddText (Theme.PartyScore.TextNameTeam2);
  TextNameTeam[2] := AddText (Theme.PartyScore.TextNameTeam3);
  BreakdownStyle := Theme.PartyScore.TextNameTeam1;
  BreakdownStyle.Size := 16;
  BreakdownStyle.Reflection := false;
  BreakdownStyle.Text := '';
  for Team := 0 to High(FRoundBreakdown) do
  begin
    BreakdownStyle.X := Round(Text[TextNameTeam[Team]].X);
    if Theme.PartyScore.RoundPointsEnabled[Team] then
      BreakdownStyle.Y := Theme.PartyScore.RoundPoints[Team].Y
    else
      BreakdownStyle.Y := Round(Text[TextNameTeam[Team]].Y) + 56;
    // Keep details below the progress bar and clear of the points column.
    case Team of
      0: BreakdownStyle.Y := Max(BreakdownStyle.Y, Theme.PartyScore.StaticTeam1.Y + Theme.PartyScore.StaticTeam1.H + 2);
      1: BreakdownStyle.Y := Max(BreakdownStyle.Y, Theme.PartyScore.StaticTeam2.Y + Theme.PartyScore.StaticTeam2.H + 2);
      2: BreakdownStyle.Y := Max(BreakdownStyle.Y, Theme.PartyScore.StaticTeam3.Y + Theme.PartyScore.StaticTeam3.H + 2);
    end;
    FRoundBreakdown[Team] := AddText(BreakdownStyle);
    Text[FRoundBreakdown[Team]].SingleLineWidth := Max(1, Text[TextScoreTeam[Team]].X - BreakdownStyle.X - 90);
  end;

  StaticTeam[0] := AddStatic (Theme.PartyScore.StaticTeam1);
  StaticTeamBG[0] := AddStatic (Theme.PartyScore.StaticTeam1BG);
  StaticTeamDeco[0] := AddStatic (Theme.PartyScore.StaticTeam1Deco);
  StaticTeam[1] := AddStatic (Theme.PartyScore.StaticTeam2);
  StaticTeamBG[1] := AddStatic (Theme.PartyScore.StaticTeam2BG);
  StaticTeamDeco[1] := AddStatic (Theme.PartyScore.StaticTeam2Deco);
  StaticTeam[2] := AddStatic (Theme.PartyScore.StaticTeam3);
  StaticTeamBG[2] := AddStatic (Theme.PartyScore.StaticTeam3BG);
  StaticTeamDeco[2] := AddStatic (Theme.PartyScore.StaticTeam3Deco);

  for Team := 0 to High(StaticTeam) do
  begin
    FBarReflection[Team] := Statics[StaticTeam[Team]].Reflection;
    FBackgroundReflection[Team] := Statics[StaticTeamBG[Team]].Reflection;
  end;
  TextWinner := AddText (Theme.PartyScore.TextWinner);

  with Theme.PartyScore.DecoTextures do
    if ChangeTextures then
    begin
      DecoTex[0] := LoadDecoration(FirstTexture, FirstColor, FirstTyp);
      DecoTex[1] := LoadDecoration(SecondTexture, SecondColor, SecondTyp);
      DecoTex[2] := LoadDecoration(ThirdTexture, ThirdColor, ThirdTyp);
    end;

  TextOffset := Length(Text);
  StaticOffset := Length(Statics);
  LoadFromTheme(Theme.PartyScore);
  FContinueText := -1;
  FContinueKey := -1;
  for CaptionIndex := 0 to High(Theme.PartyScore.Text) do
    if Theme.PartyScore.Text[CaptionIndex].Text = Language.Translate('PARTY_LEGEND_CONTINUE') then
      FContinueText := TextOffset + CaptionIndex;
  if FContinueText >= 0 then
    for CaptionIndex := 0 to High(Theme.PartyScore.Statics) do
      if SameText(Theme.PartyScore.Statics[CaptionIndex].Tex, 'ButtonEnter') then
        FContinueKey := StaticOffset + CaptionIndex;
  HintStyle := Theme.PartyScore.TextWinner;
  HintStyle.X := RenderW div 2;
  HintStyle.Y := Max(497, BreakdownStyle.Y + 46);
  HintStyle.W := 690;
  HintStyle.H := 24;
  HintStyle.Reflection := false;
  HintStyle.Size := 18;
  HintStyle.Align := 1;
  HintStyle.Text := '';
  FRosterHint := AddText(HintStyle);
  Dec(HintStyle.Y, 23);
  FAudienceHint := AddText(HintStyle);
  WinnerCaption := -1;
  for CaptionIndex := 0 to High(Theme.PartyScore.Text) do
    if Theme.PartyScore.Text[CaptionIndex].Text = Language.Translate('PARTY_SCORE_WINS2') then
    begin
      WinnerCaption := TextOffset + CaptionIndex;
      Break;
    end;
end;

destructor TScreenPartyScore.Destroy();
begin
  DecoTex[0].Free;
  DecoTex[1].Free;
  Decotex[2].Free;
  inherited;
end;

function TScreenPartyScore.Draw: boolean;
var
  Caption: UTF8String;
begin
  Caption := '';
  if ScreenPartyPlayer.RosterEditOpen and not RemoteBridgeIPC.PartyRosterEditSupported then
    ScreenPartyPlayer.CloseFormation;
  if Party.CanEditRoster and RemoteBridgeIPC.PartyRosterEditSupported then
  begin
    if AudienceOpen or ScreenPopupCheck.Visible or ScreenPartyPlayer.RosterEditReady then
      PublishRosterAvailability('waiting')
    else PublishRosterAvailability('available');
  end
  else PublishRosterAvailability('closed');
  if ScreenPartyPlayer.RosterEditReady then Caption := Language.Translate('PARTY_ROSTER_READY')
  else if ScreenPartyPlayer.RosterEditOpen then Caption := Language.Translate('PARTY_ROSTER_OPEN')
  else if ScreenPartyPlayer.DesktopRosterEditAvailable and RemoteBridgeIPC.PartyRosterEditSupported then
    Caption := Language.Translate('PARTY_ROSTER_EDIT_BOTH')
  else if Party.CanEditRoster and (RemoteBridgeIPC.PartyRosterEditSupported or
    ScreenPartyPlayer.DesktopRosterEditAvailable) then
    Caption := Language.Translate('PARTY_ROSTER_EDIT');
  if Text[FRosterHint].Text <> Caption then Text[FRosterHint].Text := Caption;
  Caption := AudienceSummary;
  if (Caption = '') and (AudienceRoundKind = pakVote) and
     not RemoteBridgeIPC.PartyAudienceSupported then
    Caption := Language.Translate('PARTY_AUDIENCE_UNAVAILABLE');
  if Voting and not AudienceOpen then
  begin
    SealAudienceVote;
    Party.FinishAudienceChoice;
    Voting := false;
    ShowTeamPage;
  end;
  if Voting then
  begin
    if WinnerCaption >= 0 then
    begin
      if Text[WinnerCaption].Text <> Caption then Text[WinnerCaption].Text := Caption;
    end
    else if Text[TextWinner].Text <> Caption then Text[TextWinner].Text := Caption;
    Caption := '';
  end;
  if Text[FAudienceHint].Text <> Caption then Text[FAudienceHint].Text := Caption;
  Result := inherited Draw;
end;

procedure TScreenPartyScore.PublishRosterAvailability(const Status: string);
var
  Packet: TJSONObject;
  Members: TJSONArray;
  Team: TParty_TeamInfo;
  Member: TParty_PlayerInfo;
begin
  if Status = FRosterAvailability then Exit;
  FRosterAvailability := Status;
  Packet := TJSONObject.Create(['type', 'party.formation.availability', 'status', Status]);
  try
    Members := TJSONArray.Create;
    Packet.Add('playerIds', Members);
    if Status <> 'closed' then
      for Team in Party.Teams do
        for Member in Team.Players do
          if Member.ParticipantId <> '' then Members.Add(Member.ParticipantId);
    RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
  finally
    Packet.Free;
  end;
end;

function TScreenPartyScore.OpenRosterForLateJoin: boolean;
begin
  Result := false;
  if not Party.CanEditRoster or not RemoteBridgeIPC.PartyRosterEditSupported or
     AudienceOpen or ScreenPopupCheck.Visible or ScreenPartyPlayer.RosterEditReady then Exit;
  if not ScreenPartyPlayer.RosterEditOpen then ScreenPartyPlayer.ToggleRosterEdit(true);
  Result := ScreenPartyPlayer.RosterEditOpen;
end;

procedure TScreenPartyScore.OnHide;
begin
  PublishRosterAvailability('closed');
  if not FResumingDesktopRoster then CloseAudience;
  if ScreenPartyPlayer.RosterEditOpen then ScreenPartyPlayer.CloseFormation;
  inherited;
end;

procedure TScreenPartyScore.OnShow;
var
  Team: integer;
  Targets, Performing: TAudienceLabels;
  Kind: TPartyAudienceKind;
begin
  inherited;
  RemoteBridgeIPC.SendGameState('results', 0, 0);
  if not FResumingDesktopRoster then FirstTeam := 0;
  Voting := false;
  Kind := AudienceRoundKind;
  if not FResumingDesktopRoster and (Kind = pakVote) and
     (Party.Rounds[Party.CurrentRound].PendingAwards.Outcome = proCompleted) then
  begin
    SetLength(Targets, Length(Party.RoundTeams));
    for Team := 0 to High(Party.RoundTeams) do Targets[Team] := Party.RoundTeams[Team].Name;
    SetLength(Performing, Length(Party.RoundTeams) * Party.TeamVoiceCount);
    for Team := 0 to High(Performing) do Performing[Team] := Party.TeamSingerParticipantId(Team);
    Voting := OpenAudience(Kind, Targets, Performing, 30000);
    if not Voting then Party.FinishAudienceChoice;
  end;
  FResumingDesktopRoster := false;
  // Keep the outro through song scores and highscores, not the Party standings.
  AudioPlayback.Stop;
  SoundLib.StartBgMusic;
  ShowTeamPage;
end;

procedure TScreenPartyScore.ShowTeamPage;
var
  TieCaption: UTF8String;
  Ranking: AParty_TeamRanking;
  RoundTeams: TPartyTeams;
  CheerScores: TPartyCheerBreakdowns;
  RoundResult: TPartyRoundResult;
  Index, Team, RoundPoints, TextIndex, Rank: integer;
  Decoration: TTexture;
  HasTeam, HasCheerScore, HasChoirScore, HasPerformanceScore: boolean;
  Total, Gain: UTF8String;
begin


  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyScore');

  // restart time
  //if (ScreenSong.Mode = smPartyTournament) then
  //  ScreenSong.CurrentPartyTime := 0;

  // get rankings for current round
  RoundResult := Party.Rounds[Party.CurrentRound].CommittedResult;
  Ranking := RoundResult.Ranking;
  CheerScores := RoundResult.CheerScores;
  RoundTeams := Party.RoundTeams;
  for Team := 0 to High(TextRoundPoints) do
  begin
    Index := FirstTeam + Team;
    HasTeam := Index < Length(RoundTeams);
    HasChoirScore := HasTeam and (Index < Length(RoundResult.ChoirScores));
    HasCheerScore := HasTeam and (Index < Length(CheerScores));
    HasPerformanceScore := HasTeam and (Index < Length(RoundResult.PerformanceBaselines)) and
      (Index < Length(RoundResult.RawScores));
    // The breakdown occupies the reflection strip below the team bar.
    Statics[StaticTeam[Team]].Reflection := FBarReflection[Team] and not HasCheerScore;
    Statics[StaticTeamBG[Team]].Reflection := FBackgroundReflection[Team] and not HasCheerScore;
    Text[FRoundBreakdown[Team]].Visible := HasCheerScore or HasChoirScore or HasPerformanceScore;
    Text[TextScoreTeam[Team]].Visible := HasTeam and not Voting;
    TextIndex := TextRoundPoints[Team];
    if TextIndex >= 0 then Text[TextIndex].Visible := HasTeam and not Voting and
      (Party.SessionFormat = pfRegular);
    Text[TextNameTeam[Team]].Visible := HasTeam;
    Statics[StaticTeam[Team]].Visible := HasTeam;
    Statics[StaticTeamBG[Team]].Visible := HasTeam;
    Statics[StaticTeamDeco[Team]].Visible := HasTeam and not Voting and
      not Theme.PartyScore.DecoTextures.ChangeTextures;
    if not HasTeam then Continue;
    Statics[StaticTeam[Team]].ApplyTeamColor(Team, RoundTeams[Index].ColorIndex);
    Statics[StaticTeamBG[Team]].ApplyTeamColor(Team, RoundTeams[Index].ColorIndex);

    if HasCheerScore and (AudienceRoundKind = pakVote) then
      Text[FRoundBreakdown[Team]].Text := Format(Language.Translate('PARTY_SCORE_AWARDS'),
        [CheerScores[Index].Singing, CheerScores[Index].Audience, CheerScores[Index].Medals,
         CheerScores[Index].Total])
    else if HasCheerScore then
      Text[FRoundBreakdown[Team]].Text := Format(Language.Translate('PARTY_SCORE_CHEER_BREAKDOWN'),
        [CheerScores[Index].Singing, CheerScores[Index].Audience, CheerScores[Index].Total])
    else if HasChoirScore then
      Text[FRoundBreakdown[Team]].Text := Language.Translate('PARTY_CHOIR_BONUS') + ': +' +
        IntToStr(RoundResult.ChoirScores[Index].Bonus)
    else if HasPerformanceScore then
      Text[FRoundBreakdown[Team]].Text := Format(Language.Translate('PARTY_SCORE_PERSONAL_PERFORMANCE'),
        [FormatFloat('0.0', 100 * RoundResult.RawScores[Index] / RoundResult.PerformanceBaselines[Index]),
         FormatFloat('0.0', RoundResult.PerformanceBaselines[Index])]);

    Text[TextNameTeam[Team]].Text := UTF8String(RoundTeams[Index].Name);
    if Theme.PartyScore.DecoTextures.ChangeTextures and (Index < Length(Ranking)) then
    begin
      Rank := Ranking[Index].Rank - 1;
      if (Rank >= 0) and (Rank < Length(DecoTex)) and Assigned(DecoTex[Rank]) then
      begin
        Statics[StaticTeamDeco[Team]].Visible := not Voting;
        Decoration := DecoTex[Rank].Clone;
        with Statics[StaticTeamDeco[Team]] do
        begin
          Decoration.X := Texture.X;
          Decoration.Y := Texture.Y;
          Decoration.W := Texture.W;
          Decoration.H := Texture.H;
          Texture.Free;
          Texture := Decoration;
        end;
      end;
    end;
    RoundPoints := Party.CurrentRoundPoints(Index);
    Total := IntToStr(RoundTeams[Index].Score);
    Gain := Format(Language.Translate('PARTY_SCORE_ROUND_POINTS'), [RoundPoints]);
    if TextIndex >= 0 then
      Text[TextIndex].Text := Gain
    else
      Total := Total + ' (' + Gain + ')';
    if Party.SessionFormat = pfTicTacToe then
    begin
      Total := '-';
      if (RoundResult.Outcome = proCompleted) and (Index < Length(RoundResult.BoardScores)) then
        Total := IntToStr(RoundResult.BoardScores[Index]);
    end;
    if (RoundResult.Kind = prkSinging) and (Length(RoundTeams) = 1) and
       (Length(RoundResult.RawScores) = 1) and
       (RoundResult.Outcome = proCompleted) then
    begin
      if HasCheerScore then Total := IntToStr(CheerScores[Index].Total)
      else if HasChoirScore then Total := IntToStr(RoundResult.ChoirScores[Index].Total)
      else Total := IntToStr(RoundResult.RawScores[0]);
    end;
    Text[TextScoreTeam[Team]].Text := Total;
    FitPartyTeamName(Text[TextNameTeam[Team]], Text[TextScoreTeam[Team]], Statics[StaticTeamBG[Team]]);
  end;

  if FContinueText >= 0 then Text[FContinueText].Visible := not Voting;
  if FContinueKey >= 0 then Statics[FContinueKey].Visible := not Voting;
  Text[TextWinner].Visible := true;
  if WinnerCaption >= 0 then Text[WinnerCaption].Visible := true;
  if Length(RoundTeams) = 1 then
  begin
    if RoundResult.Outcome = proCompleted then
      Text[TextWinner].Text := Language.Translate('PARTY_SOLO_ROUND_COMPLETE')
    else
      Text[TextWinner].Text := Language.Translate('PARTY_SOLO_ROUND_NO_SCORE');
    if WinnerCaption >= 0 then Text[WinnerCaption].Visible := false;
    Exit;
  end;
  if Voting then
  begin
    Text[TextWinner].Text := Language.Translate('MODE_AUDIENCECHOICE_NAME');
    Exit;
  end;
  //Set Winnertext
  Text[TextWinner].Text := Format(Language.Translate('PARTY_SCORE_WINS'), [Party.GetWinnerString(Party.CurrentRound)]);
  TieCaption := Party.GetTieCaption(Ranking);
  if WinnerCaption >= 0 then
  begin
    if TieCaption = '' then
      Text[WinnerCaption].Text := Language.Translate('PARTY_SCORE_WINS2')
    else
      Text[WinnerCaption].Text := TieCaption;
  end
  else if TieCaption <> '' then
    Text[TextWinner].Text := TieCaption;

  //start Background-Music

  if Length(Party.RoundTeams) > 3 then
    Text[TextWinner].Text := Text[TextWinner].Text + Format('  < %d/%d >',
      [FirstTeam div 3 + 1, (Length(Party.RoundTeams) + 2) div 3]);

end;

end.
