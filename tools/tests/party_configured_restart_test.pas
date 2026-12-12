program PartyConfiguredRestartTest;

{$mode delphi}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UBeatTimer, UGraphic, UIni, ULanguage, UMusic, UNote, UParty,
  UPartyConfiguredRules, UPartyOptions, UScreenSingController, UScreenSong,
  USingScores, USong;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

var
  Mode: TParty_ModeInfo;
  Options: TPartyRoundOptionValues;
  Index: integer;
  Rows: TPartyScoreRows;
begin
  Ini := TIni.Create;
  Language := TLanguage(TLanguage.NewInstance);
  LyricsState := TLyricsState(TLyricsState.NewInstance);
  ScreenSong := TScreenSong(TScreenSong.NewInstance);
  ScreenSong.Mode := smPartyClassic;
  ScreenSing := TScreenSingController(TScreenSingController.NewInstance);
  ScreenSing.Scores := TSingScores(TSingScores.NewInstance);
  Party := TPartyGame.Create;
  Party.DefaultModeInfo(Mode);
  Mode.Name := Party_Formation_Mode;
  Mode.CanParty := true;
  Mode.ConfiguredKind := cpkRandom;
  Mode.Options := ConfiguredPartyOptions(cpkRandom, 1, false, false);
  Check(Party.RegisterMode(Mode), 'Register the configured round');
  SetLength(Options, 1);
  Options[0] := ResolvePartyOptions(Mode.Options, nil);
  for Index := 0 to High(Mode.Options) do
    if (Mode.Options[Index].Key = 'min_target') or (Mode.Options[Index].Key = 'max_target') then
      Options[0][Index] := 1000;
  for Index := 0 to 1 do
  begin
    Party.AddTeam('Team ' + IntToStr(Index + 1));
    Party.AddPlayer(Index, 'Singer');
  end;
  SetLength(Player, 2);
  Check(Party.StartGame(ARounds.Create(0), Options), 'Start the race');
  Party.CallBeforeSing;
  Player[0].Score := 1200;
  Party.CallOnSing;
  Check(ScreenSing.Settings.Finish and (Party.Rounds[0].Ranking[0].Rank = 1), 'First team finishes');

  // R can arrive after target detection and before the next frame opens results.
  for Index := 0 to High(Player) do Player[Index].ResetScores;
  ScreenSing.Settings.Finish := false;
  Party.CallBeforeSing(true);
  Player[1].Score := 1200;
  Party.CallOnSing;
  Check(ScreenSing.Settings.Finish and (Party.Rounds[0].Ranking[1].Rank = 1), 'Retry awards the new winner');
  Check((Length(ScreenSing.Scores.CurrentTeamRows) = 2) and
    (ScreenSing.Scores.CurrentTeamRows[1].Value = 1200), 'Retry publishes fresh team scores');
  // Simulate settled choir credit after the winning frame froze the ranking.
  Rows := ScreenSing.Scores.CurrentTeamRows;
  Rows[1].HasChoirBonus := true;
  Rows[0].HasChoirBonus := true;
  Rows[1].ChoirBonus := 500;
  Rows[1].Value := 1700;
  Party.CompleteSingingRound;
  Rows[1].Value := 0;
  with Party.Rounds[0].CommittedResult do
  begin
    Check(Length(ChoirScores) = 2, 'Single-voice choir scores committed');
    Check((ChoirScores[1].Total = 1700) and (ChoirScores[1].Bonus = 500), 'Keep the published choir score');
    Check(RawScores[1] = 1200, 'Choir bonus must not change singer scores');
  end;
  WriteLn('Configured Party restart passed');
end.
