program PartyStandingsColorsTest;

{$mode Delphi}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, sdl2, UCommon, UGraphic, UHelp, UIni, ULanguage, ULog,
  UMenuStatic, UMenuText, UPartyRoundResults, UParty, URenderer, UScreenPartyWin, UThemes;

type
  TTestWinScreen = class(TScreenPartyWin)
    procedure SeedMedalTextures;
    function MedalVisible(Row, Rank: integer): boolean;
  end;

procedure TTestWinScreen.SeedMedalTextures;
var
  Row, Rank: integer;
begin
  for Row := 1 to High(RankDecoration) do
    for Rank := 1 to High(RankDecoration[Row]) do
    begin
      RankDecoration[Row, Rank] := Length(Statics);
      SetLength(Statics, Length(Statics) + 1);
      Statics[High(Statics)] := TStatic.Create(TTexture(TTexture.NewInstance));
    end;
end;

function TTestWinScreen.MedalVisible(Row, Rank: integer): boolean;
begin
  Result := Statics[RankDecoration[Row, Rank]].Visible;
end;

var
  Screen: TTestWinScreen;
  I: integer;
  Expected: TRGB;

procedure Check(Value: boolean; const MessageText: string);
begin
  if not Value then raise Exception.Create(MessageText);
end;

function HasTint(Item: TStatic; const RGB: TRGB): boolean;
begin
  Result := (Abs(Item.Texture.ColR - RGB.R) < 0.0001) and
    (Abs(Item.Texture.ColG - RGB.G) < 0.0001) and (Abs(Item.Texture.ColB - RGB.B) < 0.0001);
end;

procedure CheckWinStreak;
var
  Index: integer;
  TeamId: UTF8String;
begin
  TeamId := Party.Teams[0].FormationId;
  SetLength(Party.Rounds, 4);
  for Index := 0 to High(Party.Rounds) do
  begin
    Party.Rounds[Index].Teams := Copy(Party.Teams, 0, 2);
    Party.Rounds[Index].CommittedResult := MakePartyQuizRoundResult(Index, [9, 2]);
  end;
  Party.Rounds[1].Teams[0] := Party.Teams[1];
  Party.Rounds[1].Teams[1] := Party.Teams[0];
  Party.Rounds[1].CommittedResult := MakePartyQuizRoundResult(1, [2, 9]);
  Party.Rounds[2].CommittedResult := MakePartyQuizRoundResult(2, [9, 9]);
  Check(Party.BestWinStreak(TeamId) = 2, 'Track wins across slot changes until a tie');
  Party.Rounds[2].CommittedResult := MakePartyQuizRoundResult(2, [0, 0]);
  Check(Party.BestWinStreak(TeamId) = 3, 'Void rounds neither count nor end the streak');
  Party.Rounds[1].Teams[1].FormationId := 'replacement';
  Check(Party.BestWinStreak(TeamId) = 1, 'Same name does not transfer a streak');
  Party.Rounds[1].Teams := Copy(Party.Teams, 0, 1);
  Party.Rounds[1].CommittedResult := MakePartyQuizRoundResult(1, [9]);
  Check(Party.BestWinStreak(TeamId) = 1, 'Solo rounds are not wins');
  Party.Rounds[1].CommittedResult := MakePartyQuizRoundResult(1, [0]);
end;

begin
  Ini := TIni.Create;
  Party := TPartyGame.Create;
  Help := THelp(THelp.NewInstance);
  Log := TLog.Create;
  Language := TLanguage(TLanguage.NewInstance);
  for I := 0 to 6 do
  begin
    Ini.TeamColor[I] := I + 7;
    Party.AddTeam('Team ' + IntToStr(I + 1));
    Party.Teams[I].Score := 7 - I;
  end;
  CheckWinStreak;
  Language.AddConst('PARTY_WIN_STREAK', '%d consecutive wins');
  // Page the actual results screen using plain textures, without a GPU.
  Screen := TTestWinScreen(TTestWinScreen.NewInstance);
  SetLength(Screen.Text, 8);
  Screen.TextWinner := 7;
  for I := 0 to High(Screen.Text) do Screen.Text[I] := TText.Create;
  SetLength(Screen.Statics, 7);
  for I := 0 to High(Screen.Statics) do
    Screen.Statics[I] := TStatic.Create(TTexture(TTexture.NewInstance));
  Screen.SeedMedalTextures;
  Screen.TextNameTeam1 := 1;
  Screen.TextNameTeam2 := 2;
  Screen.TextNameTeam3 := 3;
  Screen.TextScoreTeam1 := 4;
  Screen.TextScoreTeam2 := 5;
  Screen.TextScoreTeam3 := 6;
  Screen.StaticTeam1BG := 1;
  Screen.StaticTeam2BG := 2;
  Screen.StaticTeam3BG := 3;
  Screen.WinnerCaption := -1;
  Screen.Statics[1].ThemeColor := 'TeamColor';
  Screen.ParseInput(SDLK_RIGHT, 0, true);
  Check(Screen.Text[0].Text = '2 consecutive wins   < 2/3 >', 'Keep the page hint beside the streak');
  Check((Screen.Text[1].Text = 'Team 4') and HasTint(Screen.Statics[1], GetPlayerColor(10)),
    'Team four should carry its own tint onto the second page');
  Check(not Screen.MedalVisible(1, 1) and not Screen.MedalVisible(1, 2) and
    not Screen.MedalVisible(1, 3), 'Fourth place has no podium medal');
  Screen.ParseInput(SDLK_RIGHT, 0, true);
  Check((Screen.Text[1].Text = 'Team 7') and HasTint(Screen.Statics[1], GetPlayerColor(13)),
    'Team seven should render without a P7Dark theme entry');
  Screen.ParseInput(SDLK_LEFT, 0, true);
  Check(HasTint(Screen.Statics[1], GetPlayerColor(10)), 'Paging back should restore team four');
  Screen.Statics[1].ThemeColor := 'P1Light';
  Screen.Statics[1].ApplyTeamColor(0, 9);
  Expected := GetPlayerLightColor(9);
  Check(HasTint(Screen.Statics[1], Expected), 'Use the light tint for a paged player-color row');
  Screen.Statics[1].ThemeColor := 'White';
  Screen.Statics[1].ApplyTeamColor(0, 13);
  Check(HasTint(Screen.Statics[1], Expected), 'Keep fixed colors from custom themes');
  for I := 0 to High(Party.Teams) do Party.Teams[I].Score := 3;
  Screen.WinnerCaption := 0;
  Screen.ParseInput(SDLK_LEFT, 0, true);
  Check(Screen.Text[0].Text = 'Tie!   < 1/3 >', 'A tie takes priority over an individual streak');
  Check(Screen.MedalVisible(1, 1), 'First page shows gold for a joint winner');
  Screen.ParseInput(SDLK_RIGHT, 0, true);
  Check((Screen.Text[1].Text = 'Team 4') and Screen.MedalVisible(1, 1),
    'A joint winner on the next page also gets gold');
  Party.Teams[0].Score := 5;
  Party.Teams[1].Score := 4;
  Screen.ParseInput(SDLK_RIGHT, 0, true);
  Check(Screen.MedalVisible(1, 3) and not Screen.MedalVisible(1, 1),
    'The first row on a later page can show a tied bronze medal');
  WriteLn('PASS: paged Party team colors and tied podium medals across seven teams');
end.
