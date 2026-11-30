unit UPartyLineCheckpoints;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

type
  TFinalizePartySentence = procedure(Track: integer; SentenceIndex: cardinal;
    OnlyPlayer: integer; ShowEffects: boolean) of object;

  TPartyLineCheckpoints = record
  private
    FNextLine: array of integer;
  public
    procedure Reset;
    procedure Dispatch(const EmptySentences: array of integer; AtSongEnd: boolean;
      FinalizeSentence: TFinalizePartySentence; var Finished: boolean);
  end;

implementation

uses Math, UMusic, UNote, UParty, UPhoneAudio, URemoteInput, USong;

procedure TPartyLineCheckpoints.Reset;
begin
  FNextLine := nil;
end;

procedure TPartyLineCheckpoints.Dispatch(const EmptySentences: array of integer;
  AtSongEnd: boolean; FinalizeSentence: TFinalizePartySentence; var Finished: boolean);
var
  Track, LineIndex, PlayerIndex, SettledBeat, CommonSettledBeat, EndBeat, Count, Maximum, I: integer;
  Points, BonusMaximum: real;
  Singers: TPartyLineSingers;
  ChartLine: PLine;
begin
  if Length(FNextLine) <> Length(CurrentSong.Tracks) then
    SetLength(FNextLine, Length(CurrentSong.Tracks));
  CommonSettledBeat := High(integer);
  if Party.TeamVoiceCount > 1 then
    for PlayerIndex := 0 to PlayersPlay - 1 do
    begin
      if not Player[PlayerIndex].DetectionReady then Exit;
      CommonSettledBeat := Min(CommonSettledBeat, Player[PlayerIndex].DetectionBeat);
    end;

  for Track := 0 to High(FNextLine) do
  begin
    if (Track <> 0) and not CurrentSong.isDuet then Continue;
    if CurrentSong.Tracks[Track].ScoreValue <= 0 then Continue;
    Count := 0;
    SettledBeat := CommonSettledBeat;
    SetLength(Singers, PlayersPlay);
    for PlayerIndex := 0 to PlayersPlay - 1 do
    begin
      if CurrentSong.isDuet and (Player[PlayerIndex].Track <> Track) then Continue;
      if not Player[PlayerIndex].DetectionReady then
      begin
        Count := 0;
        Break;
      end;
      I := Player[PlayerIndex].DetectionBeat;
      if not AtSongEnd and not Party.LocalTeamSingerSlot(PlayerIndex) and
         RemoteInputProcessor.HasAssignedPlayer(PlayerIndex) and
         not PhoneAudio.Enabled then
        Dec(I, REMOTE_INPUT_LATE_BEAT_WINDOW);
      SettledBeat := Min(SettledBeat, I);
      Singers[Count].Player := PlayerIndex + 1;
      Inc(Count);
    end;
    if Count = 0 then Continue;
    SetLength(Singers, Count);

    while FNextLine[Track] <= CurrentSong.Tracks[Track].High do
    begin
      LineIndex := FNextLine[Track];
      ChartLine := @CurrentSong.Tracks[Track].Lines[LineIndex];
      if (ChartLine.ScoreValue <= 0) or (ChartLine.HighNote < 0) then
      begin
        Inc(FNextLine[Track]);
        Continue;
      end;
      EndBeat := ChartLine.Notes[ChartLine.HighNote].EndBeat;
      if EndBeat - Ord(AtSongEnd) > SettledBeat then Break;
      BonusMaximum := MAX_SONG_LINE_BONUS / (Length(CurrentSong.Tracks[Track].Lines) -
        EmptySentences[Track]);
      Maximum := Round(BonusMaximum + (MAX_SONG_SCORE - MAX_SONG_LINE_BONUS) *
        ChartLine.ScoreValue / CurrentSong.Tracks[Track].ScoreValue);
      for I := 0 to High(Singers) do
      begin
        PlayerIndex := Singers[I].Player - 1;
        GetPlayerSentenceScore(PlayerIndex, Track, LineIndex, Points);
        if not Player[PlayerIndex].SentenceFinalized[Track][LineIndex] then
          FinalizeSentence(Track, LineIndex, PlayerIndex, false);
        Points := Points + Player[PlayerIndex].SentenceBonus[Track][LineIndex];
        Singers[I].ExactScore := Max(0, Points);
        Singers[I].Score := EnsureRange(Round(Points), 0, Maximum);
        Singers[I].Perfect := Player[PlayerIndex].FullyHitLine(Track, LineIndex);
      end;
      Inc(FNextLine[Track]);
      Party.CallOnLine(Track + 1, LineIndex + 1, EndBeat, Maximum, Singers);
      // The line callback can finish the performance synchronously.
      if Finished then Exit;
    end;
  end;
end;

end.
