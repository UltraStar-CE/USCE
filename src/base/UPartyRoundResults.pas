unit UPartyRoundResults;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

type
  TPartyRoundKind = (prkSinging, prkQuiz);
  TPartyRoundOutcome = (proPending, proCompleted, proVoid);
  TPartyRankMethod = (prmDense, prmCompetition);

  TParty_TeamRanking = record
    Team, Rank: integer;
  end;
  AParty_TeamRanking = array of TParty_TeamRanking;
  TPartyRoundScores = array of integer;
  TPartyPerformanceBaselines = array of double;
  TPartyCheerBreakdown = record
    Singing, Audience, Medals, Total: integer;
  end;
  TPartyCheerBreakdowns = array of TPartyCheerBreakdown;

  TPartyChoirScore = record
    Bonus, Total: integer;
  end;

  TPartyRoundResult = record
    Id: integer;
    Kind: TPartyRoundKind;
    Outcome: TPartyRoundOutcome;
    RawScores: TPartyRoundScores; // Singer slots for singing, team slots for quiz.
    BoardScores: TPartyRoundScores; // Final displayed values in team order.
    PerformanceBaselines: TPartyPerformanceBaselines;
    ChoirScores: array of TPartyChoirScore; // Final team totals, separate from singer scores.
    CheerScores: TPartyCheerBreakdowns; // Rapid Tap breakdown by team slot.
    Ranking: AParty_TeamRanking; // In team or entrant slot order.
    Points: TPartyRoundScores; // Standings points by team or entrant slot.
  end;

function CombineAudienceChoice(Singing, Cheers, Medals, MedalMax: integer;
  HasCheers: boolean): TPartyCheerBreakdown;
function CombinePartyCheerScore(RawSinging, AudiencePoints: integer;
  HasRoundCheers: boolean): TPartyCheerBreakdown;
// Round results are indexed by team. Standings list the leaders first, stable on ties.
function RankPartyStandings(const Scores: array of integer): AParty_TeamRanking;
function RankPartyScores(const Scores: array of integer; Method: TPartyRankMethod): AParty_TeamRanking;
function RankPartyPerformance(const Scores: array of integer;
  const Baselines: TPartyPerformanceBaselines): AParty_TeamRanking;
function MakePartyRoundResult(Id: integer; Kind: TPartyRoundKind;
  const RawScores: array of integer; const Ranking: AParty_TeamRanking;
  Outcome: TPartyRoundOutcome): TPartyRoundResult;
function MakePartyQuizRoundResult(Id: integer; const Scores: array of integer): TPartyRoundResult;
function TryCommitPartyRound(var Target: TPartyRoundResult; ExpectedId: integer;
  ExpectedKind: TPartyRoundKind; const Candidate: TPartyRoundResult): boolean;

implementation

uses Math;

function CombineAudienceChoice(Singing, Cheers, Medals, MedalMax: integer;
  HasCheers: boolean): TPartyCheerBreakdown;
var
  Share: integer;
begin
  Share := 10000 div (1 + Ord(HasCheers) + Ord(MedalMax > 0));
  Result := Default(TPartyCheerBreakdown);
  if HasCheers then
    Result.Audience := Round(Share * (EnsureRange(Cheers, 0, 5000) / 5000));
  if MedalMax > 0 then
    Result.Medals := Round(Share * (EnsureRange(Medals, 0, MedalMax) / MedalMax));
  Result.Singing := Round((10000 - Share * (Ord(HasCheers) + Ord(MedalMax > 0))) *
    (EnsureRange(Singing, 0, 10000) / 10000));
  Result.Total := Result.Singing + Result.Audience + Result.Medals;
end;

function CombinePartyCheerScore(RawSinging, AudiencePoints: integer;
  HasRoundCheers: boolean): TPartyCheerBreakdown;
begin
  Result.Medals := 0;
  Result.Singing := RawSinging;
  Result.Audience := 0;
  if HasRoundCheers then
  begin
    Result.Singing := EnsureRange(RawSinging, 0, 10000) div 2;
    Result.Audience := EnsureRange(AudiencePoints, 0, 5000);
  end;
  Result.Total := Result.Singing + Result.Audience;
end;

type
  TPartyRankOrder = (proTeamSlot, proStanding);

function RankPartyValues(const Scores: array of integer; const Baselines: TPartyPerformanceBaselines;
  Method: TPartyRankMethod; Order: TPartyRankOrder): AParty_TeamRanking;
var
  Slot, Index, InsertAt, Rank, Dest: integer;
  Ordered: TPartyRoundScores;

  function Compare(Left, Right: integer): TValueRelationship;
  begin
    if Length(Baselines) = 0 then Exit(CompareValue(Scores[Left], Scores[Right]));
    Result := CompareValue(Scores[Left] / Baselines[Left], Scores[Right] / Baselines[Right]);
  end;

begin
  Result := nil;
  SetLength(Result, Length(Scores));
  SetLength(Ordered, Length(Scores));
  for Slot := 0 to High(Scores) do
  begin
    InsertAt := Slot;
    while (InsertAt > 0) and (Compare(Ordered[InsertAt - 1], Slot) = LessThanValue) do
    begin
      Ordered[InsertAt] := Ordered[InsertAt - 1];
      Dec(InsertAt);
    end;
    Ordered[InsertAt] := Slot;
  end;
  Rank := 1;
  for Index := 0 to High(Ordered) do
  begin
    Slot := Ordered[Index];
    if (Index > 0) and (Compare(Slot, Ordered[Index - 1]) <> EqualsValue) then
      if Method = prmCompetition then Rank := Index + 1 else Inc(Rank);
    if Order = proStanding then Dest := Index else Dest := Slot;
    Result[Dest].Team := Slot;
    Result[Dest].Rank := Rank;
  end;
end;

function RankPartyStandings(const Scores: array of integer): AParty_TeamRanking;
begin
  Result := RankPartyValues(Scores, nil, prmDense, proStanding);
end;

function RankPartyScores(const Scores: array of integer; Method: TPartyRankMethod): AParty_TeamRanking;
begin
  Result := RankPartyValues(Scores, nil, Method, proTeamSlot);
end;

function RankPartyPerformance(const Scores: array of integer;
  const Baselines: TPartyPerformanceBaselines): AParty_TeamRanking;
var
  Baseline: double;
begin
  if Length(Scores) <> Length(Baselines) then Exit(nil);
  for Baseline in Baselines do
    if Baseline <= 0 then Exit(nil);
  Result := RankPartyValues(Scores, Baselines, prmDense, proTeamSlot);
end;

function MakePartyRoundResult(Id: integer; Kind: TPartyRoundKind;
  const RawScores: array of integer; const Ranking: AParty_TeamRanking;
  Outcome: TPartyRoundOutcome): TPartyRoundResult;
var
  Slot: integer;
begin
  Result := Default(TPartyRoundResult);
  Result.Id := Id;
  Result.Kind := Kind;
  Result.Outcome := Outcome;
  SetLength(Result.RawScores, Length(RawScores));
  for Slot := 0 to High(RawScores) do Result.RawScores[Slot] := RawScores[Slot];
  if Outcome = proCompleted then
  begin
    Result.Ranking := Copy(Ranking);
    SetLength(Result.Points, Length(Ranking));
  end;
end;

function MakePartyQuizRoundResult(Id: integer; const Scores: array of integer): TPartyRoundResult;
var
  Score: integer;
begin
  for Score in Scores do
    if Score > 0 then
      Exit(MakePartyRoundResult(Id, prkQuiz, Scores, RankPartyScores(Scores, prmDense), proCompleted));
  Result := MakePartyRoundResult(Id, prkQuiz, Scores, nil, proVoid);
end;

function TryCommitPartyRound(var Target: TPartyRoundResult; ExpectedId: integer;
  ExpectedKind: TPartyRoundKind; const Candidate: TPartyRoundResult): boolean;
begin
  Result := (Candidate.Id = ExpectedId) and (Candidate.Kind = ExpectedKind) and
    (Candidate.Outcome <> proPending) and
    ((Target.Outcome = proPending) or (Target.Id < Candidate.Id));
  if not Result then Exit;
  Target := Candidate;
  Target.RawScores := Copy(Candidate.RawScores);
  Target.BoardScores := Copy(Candidate.BoardScores);
  Target.PerformanceBaselines := Copy(Candidate.PerformanceBaselines);
  Target.ChoirScores := Copy(Candidate.ChoirScores);
  Target.CheerScores := Copy(Candidate.CheerScores);
  Target.Ranking := Copy(Candidate.Ranking);
  Target.Points := Copy(Candidate.Points);
end;

end.
