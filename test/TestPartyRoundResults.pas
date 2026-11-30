program TestPartyRoundResults;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, UPartyRoundResults;

procedure Check(Condition: boolean; const Failure: string);
begin
  if not Condition then raise Exception.Create(Failure);
end;

procedure CheckCustomRound;
var
  Raw, QuizPoints: TPartyRoundScores;
  Ranking: AParty_TeamRanking;
  Candidate, Stored: TPartyRoundResult;
begin
  SetLength(Raw, 4);
  Raw[0] := 777;
  Raw[1] := 830;
  Raw[2] := 920;
  Raw[3] := 750;

  // Custom rule gives both teams first place even though the raw takes differ.
  Ranking := RankPartyScores([50, 50], prmDense);
  Candidate := MakePartyRoundResult(0, prkSinging, Raw, Ranking, proCompleted);
  Candidate.Points[0] := 1;
  Candidate.Points[1] := 1;
  Check(not TryCommitPartyRound(Stored, 0, prkQuiz, Candidate), 'Reject the wrong mode');
  Check(not TryCommitPartyRound(Stored, 1, prkSinging, Candidate), 'Reject a stale round');
  Check(TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Commit a rule result');
  Check(not TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Reject a repeated end');
  Raw[0] := 0;
  Ranking[0].Rank := 2;
  Candidate.RawScores[1] := 0;
  Candidate.Ranking[1].Rank := 2;
  Candidate.Points[0] := 0;
  Check((Stored.RawScores[0] = 777) and (Stored.RawScores[1] = 830) and
    (Stored.RawScores[2] = 920) and (Stored.RawScores[3] = 750),
    'Preserve every individual score in lane order');
  Check((Stored.Ranking[0].Rank = 1) and (Stored.Ranking[1].Rank = 1) and
    (Stored.Points[0] = 1) and (Stored.Points[1] = 1),
    'Keep standings points and a shared placement independent of raw scores');

  Candidate := MakePartyRoundResult(1, prkSinging, Raw, Ranking, proVoid);
  Check(TryCommitPartyRound(Stored, 1, prkSinging, Candidate), 'Record an aborted singing round');
  Check((Stored.Outcome = proVoid) and (Length(Stored.Ranking) = 0) and
    (Length(Stored.Points) = 0), 'An abort has neither placement nor standings credit');

  SetLength(QuizPoints, 3);
  QuizPoints[0] := 2;
  QuizPoints[1] := 5;
  QuizPoints[2] := 5;
  Candidate := MakePartyRoundResult(2, prkQuiz, QuizPoints,
    RankPartyScores(QuizPoints, prmDense), proCompleted);
  Check(TryCommitPartyRound(Stored, 2, prkQuiz, Candidate), 'Commit a quiz round');
  Check((Stored.Ranking[0].Rank = 2) and (Stored.Ranking[1].Rank = 1) and
    (Stored.Ranking[2].Rank = 1), 'Quiz keeps dense rankings in team-slot order');
  Check(not TryCommitPartyRound(Stored, 2, prkQuiz, Candidate), 'Repeated quiz finish is ignored');
end;

begin
  CheckCustomRound;
  WriteLn('Party round results passed');
end.
