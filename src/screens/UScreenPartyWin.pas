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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenPartyWin.pas $
 * $Id: UScreenPartyWin.pas 2246 2010-04-18 13:43:36Z tobigun $
 *}

unit UScreenPartyWin;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplay,
  UMenu,
  UMusic,
  UThemes,
  sdl2,
  SysUtils;

type
  TScreenPartyWin = class(TMenu)
    private
      FirstTeam: integer;
      PageHint: cardinal;
      procedure ShowTeamPage;
    protected
      RankDecoration: array[1..3, 1..3] of cardinal;
    public
      TextScoreTeam1:    cardinal;
      TextScoreTeam2:    cardinal;
      TextScoreTeam3:    cardinal;
      TextNameTeam1:     cardinal;
      TextNameTeam2:     cardinal;
      TextNameTeam3:     cardinal;
      StaticTeam1:       cardinal;
      StaticTeam1BG:     cardinal;
      StaticTeam2:       cardinal;
      StaticTeam2BG:     cardinal;
      StaticTeam3:       cardinal;
      StaticTeam3BG:     cardinal;
      TextWinner:        cardinal;
      WinnerCaption: integer;

      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
  end;

const
  ID='ID_035';   //for help system

implementation

uses
  UGraphic,
  UHelp,
  ULanguage,
  ULog,
  UMain,
  UParty,
  UPartyResultPresenter,
  UUnicodeUtils;

function TScreenPartyWin.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
begin
  Result := true;
  if (PressedDown) then
  begin // Key Down
    if (PressedKey = SDLK_LEFT) or (PressedKey = SDLK_RIGHT) then
    begin
      if (PressedKey = SDLK_LEFT) and (FirstTeam >= 3) then Dec(FirstTeam, 3)
      else if (PressedKey = SDLK_RIGHT) and (FirstTeam + 3 < Length(Party.StandingsTeams)) then Inc(FirstTeam, 3)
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
          AudioPlayback.PlaySound(SoundLib.Start);
          FadeTo(@ScreenMain);
        end;
      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;
    end;
  end;
end;

constructor TScreenPartyWin.Create;
var
  CaptionIndex, TextOffset: integer;
  Row, Rank: integer;
  Decoration, RowDecoration: TThemeStatic;
  RankStyle: array[1..3] of TThemeStatic;
  HintStyle: TThemeText;
begin
  inherited Create;

  TextScoreTeam1 := AddText (Theme.PartyWin.TextScoreTeam1);
  TextScoreTeam2 := AddText (Theme.PartyWin.TextScoreTeam2);
  TextScoreTeam3 := AddText (Theme.PartyWin.TextScoreTeam3);
  TextNameTeam1 := AddText (Theme.PartyWin.TextNameTeam1);
  TextNameTeam2 := AddText (Theme.PartyWin.TextNameTeam2);
  TextNameTeam3 := AddText (Theme.PartyWin.TextNameTeam3);

  StaticTeam1 := AddStatic (Theme.PartyWin.StaticTeam1);
  StaticTeam1BG := AddStatic (Theme.PartyWin.StaticTeam1BG);
  StaticTeam2 := AddStatic (Theme.PartyWin.StaticTeam2);
  StaticTeam2BG := AddStatic (Theme.PartyWin.StaticTeam2BG);
  StaticTeam3 := AddStatic (Theme.PartyWin.StaticTeam3);
  StaticTeam3BG := AddStatic (Theme.PartyWin.StaticTeam3BG);

  RankStyle[1] := Theme.PartyWin.StaticTeam1Deco;
  RankStyle[2] := Theme.PartyWin.StaticTeam2Deco;
  RankStyle[3] := Theme.PartyWin.StaticTeam3Deco;
  for Row := 1 to High(RankStyle) do
  begin
    RowDecoration := RankStyle[Row];
    for Rank := 1 to High(RankStyle) do
    begin
      Decoration := RankStyle[Rank];
      Decoration.X := RowDecoration.X;
      Decoration.Y := RowDecoration.Y;
      Decoration.Z := RowDecoration.Z;
      if (Decoration.W > 0) and (Decoration.H > 0) then
      begin
        Decoration.W := RowDecoration.W;
        Decoration.H := RowDecoration.H;
      end;
      Decoration.ReflectionSpacing := RowDecoration.ReflectionSpacing;
      RankDecoration[Row, Rank] := AddStatic(Decoration);
    end;
  end;

  TextWinner := AddText (Theme.PartyWin.TextWinner);

  TextOffset := Length(Text);
  LoadFromTheme(Theme.PartyWin);
  WinnerCaption := -1;
  for CaptionIndex := 0 to High(Theme.PartyWin.Text) do
    if Theme.PartyWin.Text[CaptionIndex].Text = Language.Translate('PARTY_WIN_DESC') then
    begin
      WinnerCaption := TextOffset + CaptionIndex;
      Break;
    end;
  if WinnerCaption < 0 then
  begin
    HintStyle := Theme.PartyWin.TextNameTeam1;
    HintStyle.X := RenderW div 2;
    HintStyle.Y := 497;
    HintStyle.W := 690;
    HintStyle.H := 24;
    HintStyle.Size := 18;
    HintStyle.Align := 1;
    HintStyle.Reflection := false;
    HintStyle.Text := '';
    PageHint := AddText(HintStyle);
  end;
end;

procedure TScreenPartyWin.OnShow;
begin
  inherited;
  FirstTeam := 0;
  ShowTeamPage;
end;

procedure TScreenPartyWin.ShowTeamPage;
var
  Standings: TPartyTeams;
  Caption: UTF8String;
  Row, Rank, Streak: integer;
  Ranking: AParty_TeamRanking;

  procedure ShowRow(RowIndex, ScoreText, NameText, TeamStatic, Background: integer);
  var
    Team: TParty_TeamInfo;
    HasTeam: boolean;
  begin
    HasTeam := FirstTeam + RowIndex < Length(Ranking);
    Text[ScoreText].Visible := HasTeam;
    Text[NameText].Visible := HasTeam;
    Statics[TeamStatic].Visible := HasTeam;
    Statics[Background].Visible := HasTeam;
    if not HasTeam then Exit;
    Team := Standings[Ranking[FirstTeam + RowIndex].Team];
    Text[ScoreText].Text := IntToStr(Team.Score);
    Text[NameText].Text := Team.Name;
    FitPartyTeamName(Text[NameText], Text[ScoreText], Statics[Background]);
    Statics[TeamStatic].ApplyTeamColor(RowIndex, Team.ColorIndex);
    Statics[Background].ApplyTeamColor(RowIndex, Team.ColorIndex);
  end;
begin
  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyWin');

  // get team ranking
  // Ranking is sorted by score
  Standings := Party.StandingsTeams;
  Ranking := Party.GetTeamRanking;
  for Row := 1 to High(RankDecoration) do
    for Rank := 1 to High(RankDecoration[Row]) do
      Statics[RankDecoration[Row, Rank]].Visible :=
        (FirstTeam + Row <= Length(Ranking)) and (Ranking[FirstTeam + Row - 1].Rank = Rank);

  //Set Winnertext
  Text[TextWinner].Text := Format(Language.Translate('PARTY_SCORE_WINS'), [Party.GetWinnerString(-1)]);
  Caption := Party.GetTieCaption(Ranking);
  if (Caption <> '') and (WinnerCaption < 0) then
  begin
    Text[TextWinner].Text := Caption;
    Caption := '';
  end
  else if (Caption = '') and (Length(Ranking) > 1) then
  begin
    Streak := Party.BestWinStreak(Standings[Ranking[0].Team].FormationId);
    if Streak >= 2 then
      Caption := Format(Language.Translate('PARTY_WIN_STREAK'), [Streak])
    else if WinnerCaption >= 0 then
      Caption := Language.Translate('PARTY_WIN_DESC');
  end;
  if Length(Standings) = 1 then
  begin
    Text[TextWinner].Text := Language.Translate('PARTY_SOLO_SESSION_COMPLETE');
    if WinnerCaption >= 0 then Text[WinnerCaption].Visible := false;
  end
  else if WinnerCaption >= 0 then Text[WinnerCaption].Visible := true;
  ShowRow(0, TextScoreTeam1, TextNameTeam1, StaticTeam1, StaticTeam1BG);
  ShowRow(1, TextScoreTeam2, TextNameTeam2, StaticTeam2, StaticTeam2BG);
  ShowRow(2, TextScoreTeam3, TextNameTeam3, StaticTeam3, StaticTeam3BG);
  if Length(Standings) > 3 then
  begin
    if Caption <> '' then Caption := Caption + '   ';
    Caption := Caption + Format('< %d/%d >', [FirstTeam div 3 + 1, (Length(Standings) + 2) div 3]);
  end;
  if WinnerCaption < 0 then
    Text[PageHint].Text := Caption
  else
    Text[WinnerCaption].Text := Caption;

end;

end.
