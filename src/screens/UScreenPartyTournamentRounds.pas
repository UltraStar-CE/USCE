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

unit UScreenPartyTournamentRounds;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UDisplay,
  UIni,
  UMenu,
  UMusic,
  UPartyTournament,
  UScreenPartyTournamentWin,
  UScreenSingController,
  UThemes,
  sdl2,
  SysUtils,
  UText;

type

  Line = record
    X: real;
    Y: real;
    H: real;
    W: real;
  end;

  TScreenPartyTournamentRounds = class(TMenu)
    private
      ResultPos: array[0..3, 0..15] of record X, Y: real end;
      FStandingsPage: integer;
      procedure ChangeStandingsPage(Page: integer);
      procedure ShowGroupStandings;

    public

      TextNamePlayer: array[0..1, 0..7] of cardinal;
      NextPlayersMark: array [0..15] of cardinal;
      TextWinner: cardinal;

      ButtonPlayer1: cardinal;
      ButtonPlayer2: cardinal;

      TextColorPlayerR: array[0..1, 0..7] of real;
      TextColorPlayerG: array[0..1, 0..7] of real;
      TextColorPlayerB: array[0..1, 0..7] of real;

      R1, G1, B1: real;
      R2, G2, B2: real;

      DR1, DG1, DB1: real;
      DR2, DG2, DB2: real;

      XResult: integer;
      YResult: integer;
      SizeResult: integer;
      FontResult: integer;
      ColorResult: TRGB;

    //private
      Lines: array [0..3, 0..15, 0..1] of Line;

      Num: array[0..1]of integer;

      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
      function Draw: boolean; override;

      procedure DrawLine(X, Y, W, H: real);
      procedure DrawLinePlayer1(X, Y, W, H: real);
      procedure DrawLinePlayer2(X, Y, W, H: real);

      procedure DrawGrid();
      procedure DrawGridBlock1();
      procedure DrawGridBlock2();

      procedure PlayerColorButton(K: integer; Interact: integer);
      function NoRepeatColors(ColorP: integer; Interaction: integer; Pos: integer):integer;
  end;

const
  ID='ID_038';   //for help system

implementation

uses
  UGraphic, UChallengeGroups,
  UHelp,
  ULanguage,
  ULog,
  UMain,
  UMenuText,
  URenderer,
  UUnicodeUtils;


procedure OnFinish(Value: boolean; Data: Pointer);
begin
  if (Value) then
  begin
    AudioPlayback.PlaySound(SoundLib.Start);
    Display.FadeTo(@ScreenMain);
  end;
end;

function TScreenPartyTournamentRounds.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var
  SDL_ModState: word;
  Player: integer;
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

    if Assigned(PartyTournament.Groups) then
      case PressedKey of
        SDLK_RIGHT, SDLK_LEFT, SDLK_DOWN, SDLK_UP: Exit;
        SDLK_PAGEUP:
          begin
            ChangeStandingsPage(0);
            Exit;
          end;
        SDLK_PAGEDOWN:
          begin
            ChangeStandingsPage(1);
            Exit;
          end;
        SDLK_RETURN:
          if (PartyTournament.PlayersCount > ChallengeBracketMaxEntrants) and
             (Interaction = ChallengePageFields) then
          begin
            if not Repeated then ChangeStandingsPage(1 - FStandingsPage);
            Exit;
          end;
      end;
    SDL_ModState := SDL_GetModState and (KMOD_LSHIFT + KMOD_RSHIFT
    + KMOD_LCTRL + KMOD_RCTRL + KMOD_LALT  + KMOD_RALT);

    // check special keys
    case PressedKey of
      SDLK_BACKSPACE,
      SDLK_ESCAPE:
        begin
          ScreenPopupCheck.ShowPopup('MSG_END_PARTY', OnFinish, nil);
        end;
      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;
      SDLK_RETURN :
        begin

          if PartyTournament.TournamentFinish or (Assigned(PartyTournament.Groups) and PartyTournament.Groups.Finished) then
          begin
            OnFinish(true, nil);
          end
          else
          begin

            if not Assigned(PartyTournament.Groups) then
            begin
              Ini.SingColor[0] := Num[0];
              Ini.SingColor[1] := Num[1];
            end;

            LoadPlayersColors;

            freeandnil(ScreenSing);
            ScreenSing  := TScreenSingController.Create;

            AudioPlayback.PlaySound(SoundLib.Start);
            FadeTo(@ScreenSong);

          end;
        end;

      // Up and Down could be done at the same time,
      // but I don't want to declare variables inside
      // functions like this one, called so many times
      SDLK_DOWN:
      begin
       if not (PartyTournament.TournamentFinish) then
       begin
        if (SDL_ModState = KMOD_LCTRL) then
         begin
           if (Interaction = PartyTournament.Next.Player1) then
             Player := 0
           else
             Player := 1;

           Num[Player] := Num[Player] - 1;
           Num[Player] := NoRepeatColors(Num[Player], Player, -1);
           PlayerColorButton(Num[Player], Interaction);
         end
         else
           InteractNext;
       end;
      end;
      SDLK_UP:
      begin
       if not (PartyTournament.TournamentFinish) then
       begin
         if (SDL_ModState = KMOD_LCTRL) then
         begin
           if (Interaction = PartyTournament.Next.Player1) then
             Player := 0
           else
             Player := 1;

           Num[Player] := Num[Player] + 1;
           Num[Player] := NoRepeatColors(Num[Player], Player, 1);
           PlayerColorButton(Num[Player], Interaction);
         end
         else
           InteractPrev;
       end;
      end;
      SDLK_RIGHT: if not (PartyTournament.TournamentFinish) then InteractNext;
      SDLK_LEFT:  if not (PartyTournament.TournamentFinish) then InteractPrev;

    end;
  end;
end;

function TScreenPartyTournamentRounds.NoRepeatColors(ColorP:integer; Interaction:integer; Pos:integer):integer;
var
  Z:integer;
begin

  if (ColorP >= 10) then
    ColorP := NoRepeatColors(1, Interaction, Pos);

  if (ColorP <= 0) then
    ColorP := NoRepeatColors(9, Interaction, Pos);

  for Z := 0 to 1 do
  begin
    if Z <> Interaction then
    begin
     if (Num[Z] = ColorP) then
       ColorP := NoRepeatColors(ColorP + Pos, Interaction, Pos)
    end;
  end;

  Result := ColorP;

end;

procedure TScreenPartyTournamentRounds.PlayerColorButton(K: integer; Interact: integer);
var
  Col, DesCol: TRGB;
begin

  Col := GetPlayerColor(K);

  Button[Interact].SelectColR:= Col.R;
  Button[Interact].SelectColG:= Col.G;
  Button[Interact].SelectColB:= Col.B;

  DesCol := GetPlayerLightColor(K);

  Button[Interact].DeselectColR:= DesCol.R;
  Button[Interact].DeselectColG:= DesCol.G;
  Button[Interact].DeselectColB:= DesCol.B;

  If (Interact = PartyTournament.Next.Player1) then
  begin
    R1 := Col.R;
    G1 := Col.G;
    B1 := Col.B;

    DR1 := DesCol.R;
    DG1 := DesCol.G;
    DB1 := DesCol.B;

    Ini.SingColor[0] := K;
  end
  else
  begin
    R2 := Col.R;
    G2 := Col.G;
    B2 := Col.B;

    DR2 := DesCol.R;
    DG2 := DesCol.G;
    DB2 := DesCol.B;

    Ini.SingColor[1] := K;
  end;

  Interaction := Interact;

end;

constructor TScreenPartyTournamentRounds.Create;
var
  I, J: integer;
  Col: TRGB;
  R, G, B: real;
  X, Y: integer;
begin
  inherited Create;

  LoadFromTheme(Theme.PartyTournamentRounds);

  X := Theme.PartyTournamentRounds.NextPlayers.X;
  Y := Theme.PartyTournamentRounds.NextPlayers.Y;

  for I := 0 to 1 do
  begin
    for J := 0 to 7 do
    begin
      TextNamePlayer[I, J] := AddButton (Theme.PartyTournamentRounds.TextNamePlayer[I, J]);
      TextColorPlayerR[I, J] := Theme.PartyTournamentRounds.TextNamePlayer[I, J].ColR;
      TextColorPlayerG[I, J] := Theme.PartyTournamentRounds.TextNamePlayer[I, J].ColG;
      TextColorPlayerB[I, J] := Theme.PartyTournamentRounds.TextNamePlayer[I, J].ColB;

      if (I = 0) then
        Theme.PartyTournamentRounds.NextPlayers.X := X +
                                                   Theme.PartyTournamentRounds.TextNamePlayer[I, J].X +
                                                   Theme.PartyTournamentRounds.TextNamePlayer[I, J].W
      else
      begin
        Theme.PartyTournamentRounds.NextPlayers.X := Theme.PartyTournamentRounds.TextNamePlayer[I, J].X - X;
        Theme.PartyTournamentRounds.NextPlayers.Align := 2;
      end;

      Theme.PartyTournamentRounds.NextPlayers.Y := Y +
                                                   Theme.PartyTournamentRounds.TextNamePlayer[I, J].Y;

      NextPlayersMark[J + I * 8] := AddText (Theme.PartyTournamentRounds.NextPlayers);
    end;
  end;

  TextWinner := AddText(Theme.PartyTournamentRounds.TextWinner);

  Num[0] := 1;
  Num[1] := 2;

  Col := GetPlayerColor(1);

  R1 := Col.R;
  G1 := Col.G;
  B1 := Col.B;

  Col := GetPlayerLightColor(1);

  DR1 := Col.R;
  DG1 := Col.G;
  DB1 := Col.B;

  Col := GetPlayerColor(2);

  R2 := Col.R;
  G2 := Col.G;
  B2 := Col.B;

  Col := GetPlayerLightColor(2);

  DR2 := Col.R;
  DG2 := Col.G;
  DB2 := Col.B;

  XResult :=    Theme.PartyTournamentRounds.TextResult.X;
  YResult :=    Theme.PartyTournamentRounds.TextResult.Y;
  FontResult := Theme.PartyTournamentRounds.TextResult.Font;
  SizeResult := Theme.PartyTournamentRounds.TextResult.Size;

  LoadColor(R, G, B, Theme.PartyTournamentRounds.TextResult.Color);

  ColorResult.R := R;
  ColorResult.G := G;
  ColorResult.B := B;

end;

procedure TScreenPartyTournamentRounds.ChangeStandingsPage(Page: integer);
begin
  if (PartyTournament.PlayersCount <= ChallengeBracketMaxEntrants) or
     (Page = FStandingsPage) then Exit;
  FStandingsPage := Page;
  Interaction := -1;
  ShowGroupStandings;
end;

procedure TScreenPartyTournamentRounds.ShowGroupStandings;
var
  Rows: TChallengeStandings;
  Heat: TChallengeHeat;
  I, Lane, First, VisibleCount, OtherFirst, OtherCount: integer;
  HasPages: boolean;
begin
  Rows := PartyTournament.Groups.Standings;
  HasPages := Length(Rows) > ChallengeBracketMaxEntrants;
  VisibleCount := ChallengePageRange(Length(Rows), FStandingsPage, First);
  if PartyTournament.Groups.CurrentHeat(Heat) then
    Text[TextWinner].Text := Format(Language.Translate('CHALLENGE_HEAT'), [Heat.Id, PartyTournament.Groups.HeatCount])
  else Text[TextWinner].Text := Language.Translate('CHALLENGE_FINAL_STANDINGS');
  for I := 0 to High(NextPlayersMark) do
  begin
    Button[I].Visible := (I < VisibleCount) or (HasPages and (I = ChallengePageFields));
    Button[I].Selectable := Button[I].Visible;
    Button[I].SetSelect(false);
    Button[I].Texture.Alpha := 1;
    Text[NextPlayersMark[I]].Text := '';
    if I < VisibleCount then
    begin
      Button[I].Text[0].Text := Format('%d. %s (%d)', [Rows[First + I].Rank,
        ScreenPartyTournamentPlayer.PlayersName[Rows[First + I].Entrant], Rows[First + I].Points]);
      for Lane := 0 to High(Heat.Entrants) do
        if Rows[First + I].Entrant = Heat.Entrants[Lane] then
          Text[NextPlayersMark[I]].Text := 'P' + IntToStr(Lane + 1);
    end;
  end;
  if HasPages then
  begin
    OtherCount := ChallengePageRange(Length(Rows), 1 - FStandingsPage, OtherFirst);
    Button[ChallengePageFields].Text[0].Text := Format(Language.Translate('CHALLENGE_STANDINGS_PAGE'),
      [OtherFirst + 1, OtherFirst + OtherCount]);
  end;
end;

procedure TScreenPartyTournamentRounds.OnShow;
var
  I, J, Count: integer;
  CountPlayer: integer;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogError('No Entry for Help-ID ' + ID + ' (ScreenPartyTournamentRounds)');

  if Assigned(PartyTournament.Groups) then
  begin
    FStandingsPage := 0;
    Interaction := -1;
    ShowGroupStandings;
    Exit;
  end;
  CountPlayer := PartyTournament.PlayersCount;

  for I := 0 to 1 do
  begin
    for J := 0 to 7 do
    begin
      Button[TextNamePlayer[I, J]].Visible := false;
      Button[TextNamePlayer[I, J]].Selectable := false;
      Button[TextNamePlayer[I, J]].Texture.Alpha := 1;

      Button[TextNamePlayer[I, J]].DeselectColR := TextColorPlayerR[I, J];
      Button[TextNamePlayer[I, J]].DeselectColG := TextColorPlayerG[I, J];
      Button[TextNamePlayer[I, J]].DeselectColB := TextColorPlayerB[I, J];

      Button[TextNamePlayer[I, J]].SetSelect(false);

      Text[NextPlayersMark[J + I * 8]].Text := '';
    end;
  end;

  for I := 0 to CountPlayer - 1 do
  begin
    J := BracketSeedOrder[I];
    Button[TextNamePlayer[J div 8, J mod 8]].Visible := true;
  end;
  Count := 0;
  PartyTournament.SelectNextPair;

  for I := 0 to 15 do
  begin
    Button[I].SetSelect(false);

    if (Button[I].Visible) then
    begin

      //Player Name
      Button[I].Text[0].Text := ScreenPartyTournamentPlayer.PlayersName[Count];

      if (PartyTournament.Next.Player1 = I) then
      begin

        PartyTournament.Next.NamePlayer1 := Button[I].Text[0].Text;

        if not(PartyTournament.TournamentFinish) then
          Button[I].Selectable := true;

        Text[NextPlayersMark[I]].Text := 'P1';

        Button[I].SelectColR := R1;
        Button[I].SelectColG := G1;
        Button[I].SelectColB := B1;

        Button[I].DeselectColR := DR1;
        Button[I].DeselectColG := DG1;
        Button[I].DeselectColB := DB1;

        Button[I].SetSelect(true);
      end;

      if (PartyTournament.Next.Player2 = I) then
      begin

        PartyTournament.Next.NamePlayer2 := Button[I].Text[0].Text;

        if not(PartyTournament.TournamentFinish) then
          Button[I].Selectable := true;

        Text[NextPlayersMark[I]].Text := 'P2';

        Button[I].SelectColR := R2;
        Button[I].SelectColG := G2;
        Button[I].SelectColB := B2;

        Button[I].DeselectColR := DR2;
        Button[I].DeselectColG := DG2;
        Button[I].DeselectColB := DB2;

        // do better
        Button[I].SetSelect(true);
        Button[I].SetSelect(false);
      end;

      Count := Count + 1;

    end;

  end;

  // eliminated players
  for I := 0 to High(PartyTournament.EliminatedPlayers) do
  begin
    Button[PartyTournament.EliminatedPlayers[I]].Texture.Alpha := 0.1;
    Button[PartyTournament.EliminatedPlayers[I]].SetSelect(false);
  end;

  if (PartyTournament.TournamentFinish = false) then
  begin
    Interaction := PartyTournament.Next.Player1;
  end
  else
  begin
    Button[PartyTournament.Next.Player1].Selectable := false;
    Button[PartyTournament.Next.Player2].Selectable := false;

    Button[PartyTournament.Next.Player1].SetSelect(false);
    Button[PartyTournament.Next.Player2].SetSelect(false);

    ScreenPopupInfo.ShowPopup(Format(Language.Translate('PARTY_MODE_TOURNAMENT_CHAMPION'), [PartyTournament.Winner]))
  end;

  Text[TextWinner].Text := PartyTournament.Winner;

end;

function TScreenPartyTournamentRounds.Draw: boolean;
begin
  DrawBG;
  if not Assigned(PartyTournament.Groups) then DrawGrid();
  Result := DrawFG;
end;

procedure TScreenPartyTournamentRounds.DrawGrid();
var
  I, J: integer;
  MaxPhase: integer;
begin
  DrawGridBlock1();
  DrawGridBlock2();

  SetFontStyle(FontResult);
  SetFontSize(SizeResult);
  SetFontItalic(false);
  SetFontColor(ColorResult.R, ColorResult.G, ColorResult.B, 1);

  MaxPhase := PartyTournament.Phase;
  if (PartyTournament.Phase = 3) then
    MaxPhase := 2;

  // draw results
  for I := 0 to MaxPhase do
  begin
    for J := 0 to 15 do
    begin
      SetFontPos(ResultPos[I, J].X, ResultPos[I, J].Y);
      if PartyTournament.Wins(I, J) >= 0 then
        PrintText(IntToStr(PartyTournament.Wins(I, J)));
    end;
  end;

  // current players line
  for I := 0 to PartyTournament.Phase do
  begin
    DrawLinePlayer1(Lines[I, PartyTournament.Next.Player1, 0].X, Lines[I, PartyTournament.Next.Player1, 0].Y, Lines[I, PartyTournament.Next.Player1, 0].W, Lines[I, PartyTournament.Next.Player1, 0].H);
    DrawLinePlayer1(Lines[I, PartyTournament.Next.Player1, 1].X, Lines[I, PartyTournament.Next.Player1, 1].Y, Lines[I, PartyTournament.Next.Player1, 1].W, Lines[I, PartyTournament.Next.Player1, 1].H);

    DrawLinePlayer2(Lines[I, PartyTournament.Next.Player2, 0].X, Lines[I, PartyTournament.Next.Player2, 0].Y, Lines[I, PartyTournament.Next.Player2, 0].W, Lines[I, PartyTournament.Next.Player2, 0].H);
    DrawLinePlayer2(Lines[I, PartyTournament.Next.Player2, 1].X, Lines[I, PartyTournament.Next.Player2, 1].Y, Lines[I, PartyTournament.Next.Player2, 1].W, Lines[I, PartyTournament.Next.Player2, 1].H);
  end;

end;


procedure TScreenPartyTournamentRounds.DrawGridBlock1();
var
  X, Y, W, H, Y1, Y2,
  YQ1, YQ2, YQ3, YQ4,
  YS1, YS2, YF1: real;
  I: integer;
begin
  H := 5;
  W := 50;

  Y1 := 0;
  Y2 := 0;

  YQ1 := 0;
  YQ2 := 0;
  YQ3 := 0;
  YQ4 := 0;

  YS1 := 0;
  YS2 := 0;

  YF1 := 0;

  // left players block
  for I := 0 to 7 do
  begin
    X := Button[TextNamePlayer[0, I]].X + Button[TextNamePlayer[0, I]].W;
    Y := Button[TextNamePlayer[0, I]].Y + (Button[TextNamePlayer[0, I]].H - H) / 2;

    DrawLine(X, Y, W, H);
    Lines[0, I, 0].X := X;
    Lines[0, I, 0].Y := Y;
    Lines[0, I, 0].W := W;
    Lines[0, I, 0].H := H;

    if (Y1 = 0) then
      Y1 := Y
    else
    begin
      if (Y2 = 0) then
        Y2 := Y
      else
      begin

        DrawLine(X + W, Y1, H, Y2 - Y1 + H);

        Lines[0, I - 2, 1].X := X + W;
        Lines[0, I - 2, 1].Y := Y1;
        Lines[0, I - 2, 1].W := H;
        Lines[0, I - 2, 1].H := (Y2 - Y1 + H)/2;

        Lines[0, I - 1, 1].X := X + W;
        Lines[0, I - 1, 1].Y := Y1 + (Y2 - Y1 + H)/2;
        Lines[0, I - 1, 1].W := H;
        Lines[0, I - 1, 1].H := (Y2 - Y1 + H)/2;

        ResultPos[0, I - 2].X := X + W + H + XResult;
        ResultPos[0, I - 2].Y := Y1 + (Y2 - Y1 + H)/2 - YResult - SizeResult;

        ResultPos[0, I - 1].X := X + W + H + XResult;
        ResultPos[0, I - 1].Y := Y1 + (Y2 - Y1 + H)/2 + YResult;

        if (YQ1 = 0) then
          YQ1 := (Y2 - Y1)/2 + Y1
        else
        begin
          if (YQ2 = 0) then
            YQ2 := (Y2 - Y1)/2 + Y1
          else
          begin
            if (YQ3 = 0) then
              YQ3 := (Y2 - Y1)/2 + Y1
          end;
        end;

        Y1 := Y;
        Y2 := 0;
      end;
    end;

  end;

  // last
  YQ4 := (Y2 - Y1)/2 + Y1;
  DrawLine(X + W, Y1, H, Y2 - Y1 + H);

  Lines[0, 6, 1].X := X + W;
  Lines[0, 6, 1].Y := Y1;
  Lines[0, 6, 1].W := H;
  Lines[0, 6, 1].H := (Y2 - Y1 + H)/2;

  Lines[0, 7, 1].X := X + W;
  Lines[0, 7, 1].Y := Y1 + (Y2 - Y1 + H)/2;
  Lines[0, 7, 1].W := H;
  Lines[0, 7, 1].H := (Y2 - Y1 + H)/2;

  ResultPos[0, 6].X := X + W + H + XResult;
  ResultPos[0, 6].Y := Y1 + (Y2 - Y1 + H)/2 - YResult - SizeResult;

  ResultPos[0, 7].X := X + W + H + XResult;
  ResultPos[0, 7].Y := Y1 + (Y2 - Y1 + H)/2 + YResult;

  // 4Final block 1
  DrawLine(X + W + H, YQ1, W - H, H);

  Lines[1, 0, 0].X := X + W;
  Lines[1, 0, 0].Y := YQ1;
  Lines[1, 0, 0].W := W;
  Lines[1, 0, 0].H := H;

  Lines[1, 1, 0].X := X + W;
  Lines[1, 1, 0].Y := YQ1;
  Lines[1, 1, 0].W := W;
  Lines[1, 1, 0].H := H;

  DrawLine(X + W + H, YQ2, W - H, H);

  Lines[1, 2, 0].X := X + W;
  Lines[1, 2, 0].Y := YQ2;
  Lines[1, 2, 0].W := W;
  Lines[1, 2, 0].H := H;

  Lines[1, 3, 0].X := X + W;
  Lines[1, 3, 0].Y := YQ2;
  Lines[1, 3, 0].W := W;
  Lines[1, 3, 0].H := H;

  DrawLine(X + W + H, YQ3, W - H, H);

  Lines[1, 4, 0].X := X + W;
  Lines[1, 4, 0].Y := YQ3;
  Lines[1, 4, 0].W := W;
  Lines[1, 4, 0].H := H;

  Lines[1, 5, 0].X := X + W;
  Lines[1, 5, 0].Y := YQ3;
  Lines[1, 5, 0].W := W;
  Lines[1, 5, 0].H := H;

  DrawLine(X + W + H, YQ4, W - H, H);

  Lines[1, 6, 0].X := X + W;
  Lines[1, 6, 0].Y := YQ4;
  Lines[1, 6, 0].W := W;
  Lines[1, 6, 0].H := H;

  Lines[1, 7, 0].X := X + W;
  Lines[1, 7, 0].Y := YQ4;
  Lines[1, 7, 0].W := W;
  Lines[1, 7, 0].H := H;

  DrawLine(X + W * 2, YQ1, H, YQ2 - YQ1 + H);

  Lines[1, 0, 1].X := X + W * 2;
  Lines[1, 0, 1].Y := YQ1;
  Lines[1, 0, 1].W := H;
  Lines[1, 0, 1].H := (YQ2 - YQ1 + H)/2;

  Lines[1, 1, 1].X := X + W * 2;
  Lines[1, 1, 1].Y := YQ1;
  Lines[1, 1, 1].W := H;
  Lines[1, 1, 1].H := (YQ2 - YQ1 + H)/2;

  Lines[1, 2, 1].X := X + W * 2;
  Lines[1, 2, 1].Y := YQ1 + (YQ2 - YQ1 + H)/2;
  Lines[1, 2, 1].W := H;
  Lines[1, 2, 1].H := (YQ2 - YQ1 + H)/2;

  Lines[1, 3, 1].X := X + W * 2;
  Lines[1, 3, 1].Y := YQ1 + (YQ2 - YQ1 + H)/2;
  Lines[1, 3, 1].W := H;
  Lines[1, 3, 1].H := (YQ2 - YQ1 + H)/2;

  ResultPos[1, 0].X := X + W * 2 + H + XResult;
  ResultPos[1, 0].Y := YQ1 + (YQ2 - YQ1 + H)/2 - YResult - SizeResult;

  ResultPos[1, 1].X := X + W * 2 + H + XResult;
  ResultPos[1, 1].Y := YQ1 + (YQ2 - YQ1 + H)/2 - YResult - SizeResult;

  ResultPos[1, 2].X := X + W * 2 + H + XResult;
  ResultPos[1, 2].Y := YQ1 + (YQ2 - YQ1 + H)/2 + YResult;

  ResultPos[1, 3].X := X + W * 2 + H + XResult;
  ResultPos[1, 3].Y := YQ1 + (YQ2 - YQ1 + H)/2 + YResult;

  DrawLine(X + W * 2, YQ3, H, YQ4 - YQ3 + H);

  Lines[1, 4, 1].X := X + W * 2;
  Lines[1, 4, 1].Y := YQ3;
  Lines[1, 4, 1].W := H;
  Lines[1, 4, 1].H := (YQ4 - YQ3 + H)/2;

  Lines[1, 5, 1].X := X + W * 2;
  Lines[1, 5, 1].Y := YQ3;
  Lines[1, 5, 1].W := H;
  Lines[1, 5, 1].H := (YQ4 - YQ3 + H)/2;

  Lines[1, 6, 1].X := X + W * 2;
  Lines[1, 6, 1].Y := YQ3 + (YQ4 - YQ3 + H)/2;
  Lines[1, 6, 1].W := H;
  Lines[1, 6, 1].H := (YQ4 - YQ3 + H)/2;

  Lines[1, 7, 1].X := X + W * 2;
  Lines[1, 7, 1].Y := YQ3 + (YQ4 - YQ3 + H)/2;
  Lines[1, 7, 1].W := H;
  Lines[1, 7, 1].H := (YQ4 - YQ3 + H)/2;

  ResultPos[1, 4].X := X + W * 2 + H + XResult;
  ResultPos[1, 4].Y := YQ3 + (YQ4 - YQ3 + H)/2 - YResult - SizeResult;

  ResultPos[1, 5].X := X + W * 2 + H + XResult;
  ResultPos[1, 5].Y := YQ3 + (YQ4 - YQ3 + H)/2 - YResult - SizeResult;

  ResultPos[1, 6].X := X + W * 2 + H + XResult;
  ResultPos[1, 6].Y := YQ3 + (YQ4 - YQ3 + H)/2 + YResult;

  ResultPos[1, 7].X := X + W * 2 + H + XResult;
  ResultPos[1, 7].Y := YQ3 + (YQ4 - YQ3 + H)/2 + YResult;

  // 2FinaL block 1
  YS1 := (YQ2 - YQ1)/2 + YQ1;
  YS2 := (YQ4 - YQ3)/2 + YQ3;

  DrawLine(X + W * 2 + H, YS1, W - H, H);

  Lines[2, 0, 0].X := X + W * 2;
  Lines[2, 0, 0].Y := YS1;
  Lines[2, 0, 0].W := W;
  Lines[2, 0, 0].H := H;

  Lines[2, 1, 0].X := X + W * 2;
  Lines[2, 1, 0].Y := YS1;
  Lines[2, 1, 0].W := W;
  Lines[2, 1, 0].H := H;

  Lines[2, 2, 0].X := X + W * 2;
  Lines[2, 2, 0].Y := YS1;
  Lines[2, 2, 0].W := W;
  Lines[2, 2, 0].H := H;

  Lines[2, 3, 0].X := X + W * 2;
  Lines[2, 3, 0].Y := YS1;
  Lines[2, 3, 0].W := W;
  Lines[2, 3, 0].H := H;

  DrawLine(X + W * 2 + H, YS2, W - H, H);

  Lines[2, 4, 0].X := X + W * 2;
  Lines[2, 4, 0].Y := YS2;
  Lines[2, 4, 0].W := W;
  Lines[2, 4, 0].H := H;

  Lines[2, 5, 0].X := X + W * 2;
  Lines[2, 5, 0].Y := YS2;
  Lines[2, 5, 0].W := W;
  Lines[2, 5, 0].H := H;

  Lines[2, 6, 0].X := X + W * 2;
  Lines[2, 6, 0].Y := YS2;
  Lines[2, 6, 0].W := W;
  Lines[2, 6, 0].H := H;

  Lines[2, 7, 0].X := X + W * 2;
  Lines[2, 7, 0].Y := YS2;
  Lines[2, 7, 0].W := W;
  Lines[2, 7, 0].H := H;

  DrawLine(X + W * 3, YS1, H, YS2 - YS1 + H);

  Lines[2, 0, 1].X := X + W * 3;
  Lines[2, 0, 1].Y := YS1;
  Lines[2, 0, 1].W := H;
  Lines[2, 0, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 1, 1].X := X + W * 3;
  Lines[2, 1, 1].Y := YS1;
  Lines[2, 1, 1].W := H;
  Lines[2, 1, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 2, 1].X := X + W * 3;
  Lines[2, 2, 1].Y := YS1;
  Lines[2, 2, 1].W := H;
  Lines[2, 2, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 3, 1].X := X + W * 3;
  Lines[2, 3, 1].Y := YS1;
  Lines[2, 3, 1].W := H;
  Lines[2, 3, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 4, 1].X := X + W * 3;
  Lines[2, 4, 1].Y := YS1 + (YS2 - YS1 + H)/2;
  Lines[2, 4, 1].W := H;
  Lines[2, 4, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 5, 1].X := X + W * 3;
  Lines[2, 5, 1].Y := YS1 + (YS2 - YS1 + H)/2;
  Lines[2, 5, 1].W := H;
  Lines[2, 5, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 6, 1].X := X + W * 3;
  Lines[2, 6, 1].Y := YS1 + (YS2 - YS1 + H)/2;
  Lines[2, 6, 1].W := H;
  Lines[2, 6, 1].H := (YS2 - YS1 + H)/2;

  Lines[2, 7, 1].X := X + W * 3;
  Lines[2, 7, 1].Y := YS1 + (YS2 - YS1 + H)/2;
  Lines[2, 7, 1].W := H;
  Lines[2, 7, 1].H := (YS2 - YS1 + H)/2;

  ResultPos[2, 0].X := X + W * 3 + H + XResult;
  ResultPos[2, 0].Y := YS1 + (YS2 - YS1 + H)/2 - YResult - SizeResult;

  ResultPos[2, 1].X := X + W * 3 + H + XResult;
  ResultPos[2, 1].Y := YS1 + (YS2 - YS1 + H)/2 - YResult - SizeResult;

  ResultPos[2, 2].X := X + W * 3 + H + XResult;
  ResultPos[2, 2].Y := YS1 + (YS2 - YS1 + H)/2 - YResult - SizeResult;

  ResultPos[2, 3].X := X + W * 3 + H + XResult;
  ResultPos[2, 3].Y := YS1 + (YS2 - YS1 + H)/2 - YResult - SizeResult;

  ResultPos[2, 4].X := X + W * 3 + H + XResult;
  ResultPos[2, 4].Y := YS1 + (YS2 - YS1 + H)/2 + YResult;

  ResultPos[2, 5].X := X + W * 3 + H + XResult;
  ResultPos[2, 5].Y := YS1 + (YS2 - YS1 + H)/2 + YResult;

  ResultPos[2, 6].X := X + W * 3 + H + XResult;
  ResultPos[2, 6].Y := YS1 + (YS2 - YS1 + H)/2 + YResult;

  ResultPos[2, 7].X := X + W * 3 + H + XResult;
  ResultPos[2, 7].Y := YS1 + (YS2 - YS1 + H)/2 + YResult;

  // Final block 1
  YF1 := (YS2 - YS1)/2 + YS1;
  DrawLine(X + W * 3 + H, YF1, W - H, H);

  for I := 0 to 7 do
  begin
    Lines[3, I, 0].X := X + W * 3;
    Lines[3, I, 0].Y := YF1;
    Lines[3, I, 0].W := W;
    Lines[3, I, 0].H := H;
  end;

end;

procedure TScreenPartyTournamentRounds.DrawGridBlock2();
var
  X, Y, W, H, Y1, Y2,
  YQ1, YQ2, YQ3, YQ4,
  YS1, YS2, YF1: real;
  I: integer;
begin

  H := 5;
  W := 50;

  Y1 := 0;
  Y2 := 0;

  YQ1 := 0;
  YQ2 := 0;
  YQ3 := 0;
  YQ4 := 0;

  YS1 := 0;
  YS2 := 0;

  YF1 := 0;

  // right players block
  for I := 0 to 7 do
  begin
    X := Button[TextNamePlayer[1, I]].X - W;
    Y := Button[TextNamePlayer[1, I]].Y + (Button[TextNamePlayer[0, I]].H - H) / 2;

    DrawLine(X, Y, W, H);
    Lines[0, I + 8, 0].X := X;
    Lines[0, I + 8, 0].Y := Y;
    Lines[0, I + 8, 0].W := W;
    Lines[0, I + 8, 0].H := H;

    if (Y1 = 0) then
      Y1 := Y
    else
    begin
      if (Y2 = 0) then
        Y2 := Y
      else
      begin

        DrawLine(X - H, Y1, H, Y2 - Y1 + H);

        Lines[0, I + 6, 1].X := X - H;
        Lines[0, I + 6, 1].Y := Y1;
        Lines[0, I + 6, 1].W := H;
        Lines[0, I + 6, 1].H := (Y2 - Y1 + H)/2;

        Lines[0, I + 7, 1].X := X - H;
        Lines[0, I + 7, 1].Y := Y1 + (Y2 - Y1 +H)/2;
        Lines[0, I + 7, 1].W := H;
        Lines[0, I + 7, 1].H := (Y2 - Y1 + H)/2;

        ResultPos[0, I + 6].X := X + H - SizeResult - XResult;
        ResultPos[0, I + 6].Y := Y1 + (Y2 - Y1 + H)/2 - YResult - SizeResult;

        ResultPos[0, I + 7].X := X + H - SizeResult - XResult;
        ResultPos[0, I + 7].Y := Y1 + (Y2 - Y1 + H)/2 + YResult;

        if (YQ1 = 0) then
          YQ1 := (Y2 - Y1)/2 + Y1
        else
        begin
          if (YQ2 = 0) then
            YQ2 := (Y2 - Y1)/2 + Y1
          else
          begin
            if (YQ3 = 0) then
              YQ3 := (Y2 - Y1)/2 + Y1
          end;
        end;

        Y1 := Y;
        Y2 := 0;
      end;
    end;

  end;

  // last
  DrawLine(X - H, Y1, H, Y2 - Y1 + H);
  YQ4 := (Y2 - Y1)/2 + Y1;

  Lines[0, 14, 1].X := X - H;
  Lines[0, 14, 1].Y := Y1;
  Lines[0, 14, 1].W := H;
  Lines[0, 14, 1].H := (Y2 - Y1 + H)/2;

  Lines[0, 15, 1].X := X - H;
  Lines[0, 15, 1].Y := Y1 + (Y2 - Y1 + H)/2;
  Lines[0, 15, 1].W := H;
  Lines[0, 15, 1].H := (Y2 - Y1 + H)/2;

  ResultPos[0, 14].X := X + H - SizeResult - XResult;
  ResultPos[0, 14].Y := Y1 + (Y2 - Y1 + H)/2 - YResult - SizeResult;

  ResultPos[0, 15].X := X + H - SizeResult - XResult;
  ResultPos[0, 15].Y := Y1 + (Y2 - Y1 + H)/2 + YResult;

  // 4Final block 2
  DrawLine(X - W, YQ1, W - H, H);

  Lines[1, 8, 0].X := X - W;
  Lines[1, 8, 0].Y := YQ1;
  Lines[1, 8, 0].W := W;
  Lines[1, 8, 0].H := H;

  Lines[1, 9, 0].X := X - W;
  Lines[1, 9, 0].Y := YQ1;
  Lines[1, 9, 0].W := W;
  Lines[1, 9, 0].H := H;

  DrawLine(X - W, YQ2, W - H, H);

  Lines[1, 10, 0].X := X - W;
  Lines[1, 10, 0].Y := YQ2;
  Lines[1, 10, 0].W := W;
  Lines[1, 10, 0].H := H;

  Lines[1, 11, 0].X := X - W;
  Lines[1, 11, 0].Y := YQ2;
  Lines[1, 11, 0].W := W;
  Lines[1, 11, 0].H := H;

  DrawLine(X - W, YQ3, W - H, H);

  Lines[1, 12, 0].X := X - W;
  Lines[1, 12, 0].Y := YQ3;
  Lines[1, 12, 0].W := W;
  Lines[1, 12, 0].H := H;

  Lines[1, 13, 0].X := X - W;
  Lines[1, 13, 0].Y := YQ3;
  Lines[1, 13, 0].W := W;
  Lines[1, 13, 0].H := H;

  DrawLine(X - W, YQ4, W - H, H);

  Lines[1, 14, 0].X := X - W;
  Lines[1, 14, 0].Y := YQ4;
  Lines[1, 14, 0].W := W;
  Lines[1, 14, 0].H := H;

  Lines[1, 15, 0].X := X - W;
  Lines[1, 15, 0].Y := YQ4;
  Lines[1, 15, 0].W := W;
  Lines[1, 15, 0].H := H;

  DrawLine(X - W - H, YQ1, H, YQ2 - YQ1 + H);

  Lines[1, 8, 1].X := X - W - H;
  Lines[1, 8, 1].Y := YQ1;
  Lines[1, 8, 1].W := H;
  Lines[1, 8, 1].H := (YQ2 - YQ1 + H)/2;

  Lines[1, 9, 1].X := X - W - H;
  Lines[1, 9, 1].Y := YQ1;
  Lines[1, 9, 1].W := H;
  Lines[1, 9, 1].H := (YQ2 - YQ1 + H)/2;

  Lines[1, 10, 1].X := X - W - H;
  Lines[1, 10, 1].Y := YQ1 + (YQ2 - YQ1 + H)/2;
  Lines[1, 10, 1].W := H;
  Lines[1, 10, 1].H := (YQ2 - YQ1 + H)/2;

  Lines[1, 11, 1].X := X - W - H;
  Lines[1, 11, 1].Y := YQ1 + (YQ2 - YQ1 + H)/2;
  Lines[1, 11, 1].W := H;
  Lines[1, 11, 1].H := (YQ2 - YQ1 + H)/2;

  ResultPos[1, 8].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 8].Y := YQ1 + (YQ2 - YQ1 + H)/2 - YResult - SizeResult;

  ResultPos[1, 9].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 9].Y := YQ1 + (YQ2 - YQ1 + H)/2 - YResult - SizeResult;

  ResultPos[1, 10].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 10].Y := YQ1 + (YQ2 - YQ1 + H)/2 + YResult;

  ResultPos[1, 11].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 11].Y := YQ1 + (YQ2 - YQ1 + H)/2 + YResult;

  DrawLine(X - W - H, YQ3, H, YQ4 - YQ3 + H);

  Lines[1, 12, 1].X := X - W - H;
  Lines[1, 12, 1].Y := YQ3;
  Lines[1, 12, 1].W := H;
  Lines[1, 12, 1].H := (YQ4 - YQ3 + H)/2;

  Lines[1, 13, 1].X := X - W - H;
  Lines[1, 13, 1].Y := YQ3;
  Lines[1, 13, 1].W := H;
  Lines[1, 13, 1].H := (YQ4 - YQ3 + H)/2;

  Lines[1, 14, 1].X := X - W - H;
  Lines[1, 14, 1].Y := YQ3 + (YQ4 - YQ3 + H)/2;
  Lines[1, 14, 1].W := H;
  Lines[1, 14, 1].H := (YQ4 - YQ3 + H)/2;

  Lines[1, 15, 1].X := X - W - H;
  Lines[1, 15, 1].Y := YQ3 + (YQ4 - YQ3 + H)/2;
  Lines[1, 15, 1].W := H;
  Lines[1, 15, 1].H := (YQ4 - YQ3 + H)/2;

  ResultPos[1, 12].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 12].Y := YQ3 + (YQ4 - YQ3 + H)/2 - YResult - SizeResult;

  ResultPos[1, 13].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 13].Y := YQ3 + (YQ4 - YQ3 + H)/2 - YResult - SizeResult;

  ResultPos[1, 14].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 14].Y := YQ3 + (YQ4 - YQ3 + H)/2 + YResult;

  ResultPos[1, 15].X := X - W + H - SizeResult - XResult;
  ResultPos[1, 15].Y := YQ3 + (YQ4 - YQ3 + H)/2 + YResult;

  // 2FinaL block 2
  YS1 := (YQ2 - YQ1)/2 + YQ1;
  YS2 := (YQ4 - YQ3)/2 + YQ3;

  DrawLine(X - W * 2, YS1, W - H, H);

  Lines[2, 8, 0].X := X - W * 2;
  Lines[2, 8, 0].Y := YS1;
  Lines[2, 8, 0].W := W;
  Lines[2, 8, 0].H := H;

  Lines[2, 9, 0].X := X - W * 2;
  Lines[2, 9, 0].Y := YS1;
  Lines[2, 9, 0].W := W;
  Lines[2, 9, 0].H := H;

  Lines[2, 10, 0].X := X - W * 2;
  Lines[2, 10, 0].Y := YS1;
  Lines[2, 10, 0].W := W;
  Lines[2, 10, 0].H := H;

  Lines[2, 11, 0].X := X - W * 2;
  Lines[2, 11, 0].Y := YS1;
  Lines[2, 11, 0].W := W;
  Lines[2, 11, 0].H := H;

  DrawLine(X - W * 2, YS2, W - H, H);

  Lines[2, 12, 0].X := X - W * 2;
  Lines[2, 12, 0].Y := YS2;
  Lines[2, 12, 0].W := W;
  Lines[2, 12, 0].H := H;

  Lines[2, 13, 0].X := X - W * 2;
  Lines[2, 13, 0].Y := YS2;
  Lines[2, 13, 0].W := W;
  Lines[2, 13, 0].H := H;

  Lines[2, 14, 0].X := X - W * 2;
  Lines[2, 14, 0].Y := YS2;
  Lines[2, 14, 0].W := W;
  Lines[2, 14, 0].H := H;

  Lines[2, 15, 0].X := X - W * 2;
  Lines[2, 15, 0].Y := YS2;
  Lines[2, 15, 0].W := W;
  Lines[2, 15, 0].H := H;

  DrawLine(X - W * 2 - H, YS1, H, YS2 - YS1 + H);
  for I := 8 to 11 do
  begin
    Lines[2, I, 1].X := X - W * 2 - H;
    Lines[2, I, 1].Y := YS1;
    Lines[2, I, 1].W := H;
    Lines[2, I, 1].H := (YS2 - YS1 + H)/2;

    ResultPos[2, I].X := X - W * 2 + H - SizeResult - XResult;
    ResultPos[2, I].Y := YS1 + (YS2 - YS1 + H)/2 - YResult - SizeResult;
  end;

  for I := 12 to 15 do
  begin
    Lines[2, I, 1].X := X - W * 2 - H;
    Lines[2, I, 1].Y := YS1 + (YS2 - YS1 + H)/2;
    Lines[2, I, 1].W := H;
    Lines[2, I, 1].H := (YS2 - YS1 + H)/2;

    ResultPos[2, I].X := X - W * 2 + H - SizeResult - XResult;
    ResultPos[2, I].Y := YS1 + (YS2 - YS1 + H)/2 + YResult;
  end;

  // Final block 2
  YF1 := (YS2 - YS1)/2 + YS1;
  DrawLine(X - W * 3, YF1, W - H, H);

  for I := 8 to 15 do
  begin
    Lines[3, I, 0].X := X - W * 3;
    Lines[3, I, 0].Y := YF1;
    Lines[3, I, 0].W := W;
    Lines[3, I, 0].H := H;
  end;

end;

procedure TScreenPartyTournamentRounds.DrawLine(X, Y, W, H: real);
begin
  with Theme.PartyTournamentRounds do
    Renderer.DrawQuad(X, Y, 0, W, H, BracketLineR, BracketLineG,
      BracketLineB, BracketLineAlpha);
end;

procedure TScreenPartyTournamentRounds.DrawLinePlayer1(X, Y, W, H: real);
var
  R, G, B: real;
begin

  if not(PartyTournament.TournamentFinish) and (Interaction = PartyTournament.Next.Player1) then
  begin
    R := R1;
    G := G1;
    B := B1;
  end
  else
  begin
    R := DR1;
    G := DG1;
    B := DB1;
  end;

  Renderer.DrawQuad(X, Y, 0, W, H, R, G, B, 1);
end;

procedure TScreenPartyTournamentRounds.DrawLinePlayer2(X, Y, W, H: real);
var
  R, G, B: real;
begin

  if not(PartyTournament.TournamentFinish) and (Interaction = PartyTournament.Next.Player2) then
  begin
    R := R2;
    G := G2;
    B := B2;
  end
  else
  begin
    R := DR2;
    G := DG2;
    B := DB2;
  end;

  Renderer.DrawQuad(X, Y, 0, W, H, R, G, B, 1);
end;

end.
