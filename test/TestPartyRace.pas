program TestPartyRace;

{$IFDEF FPC}{$MODE OBJFPC}{$ENDIF}

uses UPartyRace, UPartyRoundResults;

procedure Check(Condition: boolean; const MessageText: string);
begin
  if Condition then Exit;
  WriteLn(MessageText);
  Halt(1);
end;

var
  Race: TPartyRace;
  Scores: TPartyRaceScores;
  Ranking: AParty_TeamRanking;
begin
  SetLength(Race.Points, 2);
  QueueRaceCheckpoint(Race, 80, TPartyRaceScores.Create(2050, 2950));
  QueueRaceCheckpoint(Race, 40, TPartyRaceScores.Create(3000, 2000));
  QueueRaceCheckpoint(Race, 40, TPartyRaceScores.Create(3000, 2000));
  QueueRaceCheckpoint(Race, 80, TPartyRaceScores.Create(2050, 2950));
  QueueRaceCheckpoint(Race, 120, TPartyRaceScores.Create(0, 60));
  QueueRaceCheckpoint(Race, 120, TPartyRaceScores.Create(0, 60));
  Scores := ApplyRaceCheckpoint(Race, 2);
  Check((Scores[0] = 3000) and (Scores[1] = 2000), 'Same-beat duet voices are grouped before awarding points');
  Scores := ApplyRaceCheckpoint(Race, 2);
  Check((Scores[0] = 4845) and (Scores[1] = 4950), 'The sole leader receives 90% at the next checkpoint');
  Check(not PartyRaceTargetReached(Scores, 5000), 'The round continues below its target');
  Scores := ApplyRaceCheckpoint(Race, 2);
  Check(Race.Evaluated and (Length(Race.Pending) = 0), 'All settled checkpoints were consumed');
  Check((Scores[0] = 4845) and (Scores[1] = 5004), 'The new leader receives 90% at the following checkpoint');
  Check(PartyRaceTargetReached(Scores, 5000), 'Adjusted team score crosses the threshold');
  Ranking := RankPartyRace(Scores, 5000, false);
  Check((Ranking[0].Rank = 2) and (Ranking[1].Rank = 1), 'Ranks reflect adjusted scores');

  Scores := TPartyRaceScores.Create(5001, 5200, 4500, 4200);
  Ranking := RankPartyRace(Scores, 5000, false);
  Check((Ranking[0].Rank = 1) and (Ranking[1].Rank = 1) and (Ranking[2].Rank = 2) and
    (Ranking[3].Rank = 3), 'Teams crossing in the same sample tie regardless of overshoot');
  Ranking := RankPartyRace(Scores, 5000, true);
  Check((Ranking[0].Rank = 1) and (Ranking[1].Rank = 1) and (Ranking[2].Rank = 4) and
    (Ranking[3].Rank = 4), 'Traditional target presets award last place to teams below target');
  Ranking := RankPartyRace(Scores, 7000, true);
  Check((Ranking[0].Rank = 4) and (Ranking[3].Rank = 4), 'Traditional presets can end without a winner');
  Check(not PartyRaceTargetReached(TPartyRaceScores.Create(10001), PartyRaceFull),
    'Full-song races have no early target');
  WriteLn('Party race tests passed');
end.
