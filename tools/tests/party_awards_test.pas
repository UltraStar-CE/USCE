program party_awards_test;

{$mode delphi}
{$assertions on}

uses UPartyRoundResults;

var A, B: TPartyCheerBreakdown;
    R: TPartyRoundResult;
    C: TPartyRoundResult;
    Ranking: AParty_TeamRanking;
begin
  Assert(Length(RankPartyStandings([])) = 0);
  Ranking := RankPartyStandings([4, 9, 2, 9]);
  Assert((Ranking[0].Team = 1) and (Ranking[0].Rank = 1));
  Assert((Ranking[1].Team = 3) and (Ranking[1].Rank = 1));
  Assert((Ranking[2].Team = 0) and (Ranking[2].Rank = 2));
  Assert((Ranking[3].Team = 2) and (Ranking[3].Rank = 3));
  Ranking := RankPartyScores([4, 9, 2, 9], prmCompetition);
  Assert((Ranking[0].Team = 0) and (Ranking[0].Rank = 3));
  A := CombineAudienceChoice(8901, 0, 0, 0, false);
  Assert(A.Total = 8901);
  A := CombineAudienceChoice(10000, 5000, 3, 3, true);
  Assert((A.Singing = 3334) and (A.Audience = 3333) and (A.Medals = 3333));
  Assert(A.Total = 10000);
  A := CombineAudienceChoice(8000, 2500, 0, 0, true);
  Assert(A.Total = 6500);
  // Two teams use a single gold pick. No silver dilutes the winning margin.
  A := CombineAudienceChoice(8000, 2500, 1, 1, true);
  B := CombineAudienceChoice(8000, 2500, 0, 1, true);
  Assert((A.Medals = 3333) and (B.Medals = 0) and (A.Total - B.Total = 3333));
  A := CombineAudienceChoice(8000, 0, 3, 3, false);
  B := CombineAudienceChoice(9000, 0, 2, 3, false);
  Assert((A.Total = 9000) and (B.Total < A.Total));
  C := MakePartyRoundResult(1, prkSinging, [8000,9000],
    RankPartyScores([A.Total,B.Total], prmDense), proCompleted);
  R := Default(TPartyRoundResult);
  Assert(TryCommitPartyRound(R, 1, prkSinging, C));
  Assert(not TryCommitPartyRound(R, 1, prkSinging, C));
  Assert((R.Ranking[0].Rank = 1) and (R.RawScores[0] = 8000));
  Assert(CombinePartyCheerScore(8000, 2500, true).Total = 6500);
end.
