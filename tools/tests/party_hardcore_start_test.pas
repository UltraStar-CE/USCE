program PartyHardcoreStartTest;

{$mode delphi}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UBeatTimer, UFiles, UGraphic, UIni, UMusic, UNote, UParty,
  UPartyOptions, UScreenSingController, UScreenSong, USong;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

var
  Options: TPartyRoundOptionValues;
  I, Mode: integer;
begin
  Ini := TIni.Create;
  ScreenSing := TScreenSingController(TScreenSingController.NewInstance);
  ScreenSong := TScreenSong(TScreenSong.NewInstance);
  ScreenSong.Mode := smPartyClassic;
  LyricsState := TLyricsState(TLyricsState.NewInstance);
  Party := TPartyGame.Create;
  Party.RegisterStockPresets;
  Mode := -1;
  for I := 0 to High(Party.Modes) do
    if Party.Modes[I].Name = 'hardcore' then Mode := I;
  Check(Mode >= 0, 'Find the stock Hardcore round');
  for I := 0 to 1 do
  begin
    Party.AddTeam('Team ' + IntToStr(I + 1));
    Party.AddPlayer(I, 'Singer');
  end;
  Options := TPartyRoundOptionValues.Create(TPartyOptionValues.Create(1));
  Check(Party.StartGame(ARounds.Create(Mode), Options), 'Start Hardcore with a one-miss limit');
  SetLength(Player, 2);
  Player[0].ScoreGolden := 300;
  Party.CallBeforeSing;
  CurrentSong := TSong(TSong.NewInstance);
  ResetSingTemp;
  SetLength(CurrentSong.Tracks, 1);
  SetLength(CurrentSong.Tracks[0].Lines, 2);
  for I := 0 to 1 do
    with CurrentSong.Tracks[0].Lines[I] do
    begin
      ScoreValue := 10;
      SetLength(Notes, 1);
      Notes[0].StartBeat := I * 30 + 10;
      Notes[0].Duration := 10;
    end;
  // The song-loaded callback runs before OnShowFinish clears the previous take's bonuses.
  Party.CallSongLoaded;
  for I := 0 to High(Player) do Player[I].ResetScores;
  LyricsState.MidBeat := 20;
  Party.CallOnSing;
  Check(not ScreenSing.Settings.Finish, 'Both teams missed the first line and remain tied');
  Player[1].Score := 100;
  LyricsState.MidBeat := 50;
  Party.CallOnSing;
  Check(ScreenSing.Settings.Finish, 'Only the first team missed twice');
  Party.CompleteSingingRound;
  Check(Party.Rounds[0].Ranking[1].Rank = 1, 'The second team won this take');
  WriteLn('Hardcore fresh-take scores passed');
end.
