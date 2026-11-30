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
      RankDecoration: array[1..3, 1..3] of cardinal;
      procedure ShowTeamPage;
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
    // Equal scores can give a row an earlier rank, but never a later one.
    for Rank := 1 to Row do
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
  TieCaption: UTF8String;
 I, Row, Rank: integer;
 Ranking: AParty_TeamRanking;

  Function GetTeamColor(Team: integer): cardinal;
  var
    NameString: string;
  begin
    NameString := 'P' + InttoStr(Team+1) + 'Dark';

    Result := ColorExists(NameString);
  end;

begin


  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyWin');

  // get team ranking
  // Ranking is sorted by score
  Standings := Party.StandingsTeams;
  Ranking := Party.GetTeamRanking;
  for Row := 1 to High(RankDecoration) do
    for Rank := 1 to Row do
      Statics[RankDecoration[Row, Rank]].Visible :=
        (FirstTeam = 0) and (Row <= Length(Ranking)) and (Ranking[Row - 1].Rank = Rank);

  //Set Winnertext
  Text[TextWinner].Text := Format(Language.Translate('PARTY_SCORE_WINS'), [Party.GetWinnerString(-1)]);
  TieCaption := Party.GetTieCaption(Ranking);
  if WinnerCaption >= 0 then
  begin
    if TieCaption = '' then
      Text[WinnerCaption].Text := Language.Translate('PARTY_WIN_DESC')
    else
      Text[WinnerCaption].Text := TieCaption;
  end
  else if TieCaption <> '' then
    Text[TextWinner].Text := TieCaption;
  if (Length(Standings) >= FirstTeam + 1) then
  begin
    Text[TextScoreTeam1].Text := IntToStr(Standings[Ranking[FirstTeam + 0].Team].Score);
    Text[TextNameTeam1].Text := Standings[Ranking[FirstTeam + 0].Team].Name;

    Text[TextScoreTeam1].Visible := true;
    Text[TextNameTeam1].Visible := true;
    Statics[StaticTeam1].Visible := true;
    Statics[StaticTeam1BG].Visible := true;

    //Set Static Color to Team Color
    if (Theme.PartyWin.StaticTeam1BG.Color = 'TeamColor') then
    begin
      I := GetTeamColor(Ranking[FirstTeam + 0].Team);
      if (I <> -1) then
      begin
        Statics[StaticTeam1BG].Texture.ColR := Color[I].RGB.R;
        Statics[StaticTeam1BG].Texture.ColG := Color[I].RGB.G;
        Statics[StaticTeam1BG].Texture.ColB := Color[I].RGB.B;
      end;
    end;

    if (Theme.PartyWin.StaticTeam1.Color = 'TeamColor') then
    begin
      I := GetTeamColor(Ranking[FirstTeam + 0].Team);
      if (I <> -1) then
      begin
        Statics[StaticTeam1].Texture.ColR := Color[I].RGB.R;
        Statics[StaticTeam1].Texture.ColG := Color[I].RGB.G;
        Statics[StaticTeam1].Texture.ColB := Color[I].RGB.B;
      end;
    end;
  end
  else
  begin
    Text[TextScoreTeam1].Visible := false;
    Text[TextNameTeam1].Visible := false;
    Statics[StaticTeam1].Visible := false;
    Statics[StaticTeam1BG].Visible := false;
  end;

  if (Length(Standings) >= FirstTeam + 2) then
  begin
    Text[TextScoreTeam2].Text := IntToStr(Standings[Ranking[FirstTeam + 1].Team].Score);
    Text[TextNameTeam2].Text := Standings[Ranking[FirstTeam + 1].Team].Name;

    Text[TextScoreTeam2].Visible := true;
    Text[TextNameTeam2].Visible := true;
    Statics[StaticTeam2].Visible := true;
    Statics[StaticTeam2BG].Visible := true;

    //Set Static Color to Team Color
    if (Theme.PartyWin.StaticTeam2BG.Color = 'TeamColor') then
    begin
      I := GetTeamColor(Ranking[FirstTeam + 1].Team);
      if (I <> -1) then
      begin
        Statics[StaticTeam2BG].Texture.ColR := Color[I].RGB.R;
        Statics[StaticTeam2BG].Texture.ColG := Color[I].RGB.G;
        Statics[StaticTeam2BG].Texture.ColB := Color[I].RGB.B;
      end;
    end;

    if (Theme.PartyWin.StaticTeam2.Color = 'TeamColor') then
    begin
      I := GetTeamColor(Ranking[FirstTeam + 1].Team);
      if (I <> -1) then
      begin
        Statics[StaticTeam2].Texture.ColR := Color[I].RGB.R;
        Statics[StaticTeam2].Texture.ColG := Color[I].RGB.G;
        Statics[StaticTeam2].Texture.ColB := Color[I].RGB.B;
      end;
    end;
  end
  else
  begin
    Text[TextScoreTeam2].Visible := false;
    Text[TextNameTeam2].Visible := false;
    Statics[StaticTeam2].Visible := false;
    Statics[StaticTeam2BG].Visible := false;
  end;

  if (Length(Standings) >= FirstTeam + 3) then
  begin
    Text[TextScoreTeam3].Text := IntToStr(Standings[Ranking[FirstTeam + 2].Team].Score);
    Text[TextNameTeam3].Text := Standings[Ranking[FirstTeam + 2].Team].Name;

    Text[TextScoreTeam3].Visible := true;
    Text[TextNameTeam3].Visible := true;
    Statics[StaticTeam3].Visible := true;
    Statics[StaticTeam3BG].Visible := true;

    //Set Static Color to Team Color
    if (Theme.PartyWin.StaticTeam3BG.Color = 'TeamColor') then
    begin
      I := GetTeamColor(Ranking[FirstTeam + 2].Team);
      if (I <> -1) then
      begin
        Statics[StaticTeam3BG].Texture.ColR := Color[I].RGB.R;
        Statics[StaticTeam3BG].Texture.ColG := Color[I].RGB.G;
        Statics[StaticTeam3BG].Texture.ColB := Color[I].RGB.B;
      end;
    end;

    if (Theme.PartyWin.StaticTeam3.Color = 'TeamColor') then
    begin
      I := GetTeamColor(Ranking[FirstTeam + 2].Team);
      if (I <> -1) then
      begin
        Statics[StaticTeam3].Texture.ColR := Color[I].RGB.R;
        Statics[StaticTeam3].Texture.ColG := Color[I].RGB.G;
        Statics[StaticTeam3].Texture.ColB := Color[I].RGB.B;
      end;
    end;
  end
  else
  begin
    Text[TextScoreTeam3].Visible := false;
    Text[TextNameTeam3].Visible := false;
    Statics[StaticTeam3].Visible := false;
    Statics[StaticTeam3BG].Visible := false;
  end;
  if Length(Party.StandingsTeams) > 3 then
    Text[TextWinner].Text := Text[TextWinner].Text + Format('  < %d/%d >',
      [FirstTeam div 3 + 1, (Length(Party.StandingsTeams) + 2) div 3]);

end;

end.
