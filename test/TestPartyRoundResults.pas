program TestPartyRoundResults;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, UPartyRoundResults, UPartyLegacyRules, UPartyChoirRules;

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
  Stored := Default(TPartyRoundResult);
  SetLength(Raw, 4);
  Raw[0] := 777;
  Raw[1] := 830;
  Raw[2] := 920;
  Raw[3] := 750;

  // Custom rule gives both teams first place even though the raw takes differ.
  Ranking := RankPartyScores([50, 50], prmDense);
  Candidate := MakePartyRoundResult(0, prkSinging, Raw, Ranking, proCompleted);
  SetLength(Candidate.BoardScores, 2);
  Candidate.BoardScores[0] := 803;
  Candidate.BoardScores[1] := 835;
  Candidate.Points[0] := 1;
  Candidate.Points[1] := 1;
  Check(not TryCommitPartyRound(Stored, 0, prkQuiz, Candidate), 'Reject the wrong mode');
  Check(not TryCommitPartyRound(Stored, 1, prkSinging, Candidate), 'Reject a stale round');
  Check(TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Commit a rule result');
  Check(not TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Reject a repeated end');
  Raw[0] := 0;
  Ranking[0].Rank := 2;
  Candidate.RawScores[1] := 0;
  Candidate.BoardScores[1] := 0;
  Check((Stored.BoardScores[0] = 803) and (Stored.BoardScores[1] = 835),
    'Keep both board totals independent of the four singer slots');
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
  Candidate := MakePartyQuizRoundResult(2, QuizPoints);
  Check(TryCommitPartyRound(Stored, 2, prkQuiz, Candidate), 'Commit a quiz round');
  Check((Stored.Ranking[0].Rank = 2) and (Stored.Ranking[1].Rank = 1) and
    (Stored.Ranking[2].Rank = 1), 'Quiz keeps dense rankings in team-slot order');
  Check(not TryCommitPartyRound(Stored, 2, prkQuiz, Candidate), 'Repeated quiz finish is ignored');
  Candidate := MakePartyQuizRoundResult(3, [0, 0, 0, 0]);
  Check(TryCommitPartyRound(Stored, 3, prkQuiz, Candidate), 'Finish a quiz with no correct answers');
  Check((Stored.Outcome = proVoid) and (Length(Stored.RawScores) = 4) and
    (Length(Stored.Ranking) = 0) and (Length(Stored.Points) = 0),
    'No correct answers produce no winner or standings points');
end;

procedure CheckRapidTapRound;
var
  Cheer: TPartyCheerBreakdown;
  CheerScores: TPartyCheerBreakdowns;
  Candidate, Stored: TPartyRoundResult;
begin
  Stored := Default(TPartyRoundResult);
  Cheer := CombinePartyCheerScore(9001, 0, false);
  Check((Cheer.Singing = 9001) and (Cheer.Audience = 0) and (Cheer.Total = 9001),
    'Preserve the full singing score when nobody cheers');
  Cheer := CombinePartyCheerScore(10000, 5100, true);
  Check((Cheer.Singing = 5000) and (Cheer.Audience = 5000) and (Cheer.Total = 10000),
    'The singing and audience contributions are each capped at 5000');

  SetLength(CheerScores, 2);
  CheerScores[0] := CombinePartyCheerScore(9001, 0, true);
  CheerScores[1] := CombinePartyCheerScore(6000, 1800, true);
  Candidate := MakePartyRoundResult(0, prkSinging, [9001, 6000],
    RankPartyScores([CheerScores[0].Total, CheerScores[1].Total], prmDense), proCompleted);
  Candidate.CheerScores := CheerScores;
  Check((Candidate.Ranking[0].Rank = 2) and (Candidate.Ranking[1].Rank = 1),
    'A team can win on its combined score and teams without cheers still count half');
  Check(TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Commit the Rapid Tap result');
  Candidate.CheerScores[1].Audience := 0;
  Check((Stored.CheerScores[1].Audience = 1800) and
    (Stored.RawScores[0] = 9001) and (Stored.RawScores[1] = 6000),
    'Snapshot the breakdown and keep the original singing scores');
end;

procedure CheckLegacyRules;
var
  State: TPartyLegacyState;
  Ranking: AParty_TeamRanking;
begin
  Check(BlindLeadHiddenMask([499, 0], 500) = 0, 'Blind lead below threshold stays visible');
  Check(BlindLeadHiddenMask([500, 0], 500) = 1, 'Blind lead includes an exact 500-point margin');
  Check(BlindLeadHiddenMask([900, 1000, 0], 500) = 3, 'Either opponent can trigger hiding in a three-way round');
  Check(BlindLeadHiddenMask([900, 1000, 0], 1000) = 2, 'Only the 1000-point margin hides the lane');
  Check(BlindLeadHiddenMask([1000, 800, 100, 0], 500) = 3, 'Blind leads hide qualifying lanes in a four-team round');

  State.Start(plrDeaf, 0, 0, nil, 0);
  Check(not State.AdvanceMute(1000) and not State.Muted, 'Deaf starts audible');
  Check(not State.AdvanceMute(10999) and not State.Muted, 'Keep the initial audible interval');
  Check(State.AdvanceMute(15000) and State.Muted, 'Mute once the first interval ends');
  Check(not State.AdvanceMute(18999) and State.Muted, 'Keep the accompaniment muted for the minimum interval');
  Check(State.AdvanceMute(21000) and not State.Muted, 'Restore the accompaniment after the mute window');
  Check(not State.AdvanceMute(26999) and not State.Muted, 'Keep the accompaniment audible for the minimum interval');
  Check(State.AdvanceMute(29000) and State.Muted, 'Deaf repeats the mute interval');
  State.Start(plrDeaf, 0, 0, nil, 0);
  Check(not State.Muted and not State.AdvanceMute(29000), 'Starting a song resets the mute state');

  State.Start(plrShortSong, 0, 0, TPartyRoundScores.Create(20, 41, 56, 100), 100);
  State.Advance(50, [], []);
  Check(not State.Reached, 'Short Song does not cut a line at halfway');
  State.Advance(55.99, [], []);
  Check(not State.Reached, 'Wait through the last note of the line');
  State.Advance(56, [], []);
  Check(State.Reached and (Length(State.Ranking) = 0), 'End at the line boundary and leave ranking to the normal scores');
  State.Start(plrShortSong, 0, 0, TPartyRoundScores.Create(50, 100), 100);
  State.Advance(50, [], []);
  Check(State.Reached, 'A line ending exactly halfway can end the song');
  State.Start(plrShortSong, 0, 0, nil, 0);
  State.Advance(100, [], []);
  Check(not State.Reached, 'An empty chart has no halfway line boundary');

  State.Start(plrMissedLines, 3, 2,
    TPartyRoundScores.Create(4, 8, 12, 16, 20), 20);
  State.Advance(3.9, [0, 0], []);
  Check(State.NextLine = 0, 'Do not count a line before its end');
  State.Advance(4, [0, 0], []);
  State.Advance(8, [100, 0], []);
  State.Advance(12, [100, 100], []);
  State.Advance(16, [100, 100], []);
  Check((State.Misses[0] = 3) and (State.Misses[1] = 3) and not State.Reached,
    'Hardcore retains cumulative misses across successes and waits for an unequal count');
  State.Advance(20, [100, 200], []);
  Ranking := State.Ranking;
  Check(State.Reached and (Ranking[0].Rank = 2) and (Ranking[1].Rank = 1),
    'Hardcore ranks the team with fewer missed lines first');

  State.Start(plrHoldRating, 75, 4, nil, 100);
  State.Advance(-1, [], [0, 0, 0, 0]);
  Check((State.RatingLimit = 0) and not State.Reached, 'Hold the Line starts at zero before chart time');
  State.Advance(37.5, [], [0.5, 0.49, 1, 0.49]);
  Check((State.RatingLimit = 0.5) and (State.Eliminated[1] = 1) and
    (State.Eliminated[3] = 1) and not State.Reached,
    'Use the inclusive rating threshold and group simultaneous dismissals');
  State.Advance(75, [], [1, 1, 0.99, 1]);
  Ranking := State.Ranking;
  Check(State.Reached and (State.RatingLimit = 1) and (Ranking[0].Rank = 1) and
    (Ranking[1].Rank = 4) and (Ranking[2].Rank = 3) and (Ranking[3].Rank = 4),
    'Reach full rating at 75 percent of the chart and rank by dismissal order');
  State.Start(plrHoldRating, 75, 2, nil, 100);
  State.Advance(100, [], [1, 1]);
  Check(Length(State.Ranking) = 0, 'A full song with two survivors keeps the singing-score fallback');
end;

procedure CheckPersonalPerformance;
var
  Baselines: TPartyPerformanceBaselines;
  Ranking: AParty_TeamRanking;
  Candidate, Stored: TPartyRoundResult;
begin
  Baselines := TPartyPerformanceBaselines.Create(6000, 9000, 4000, 5000);
  Ranking := RankPartyPerformance([5460, 7407, 4200, 4550], Baselines);
  Check((Ranking[0].Rank = 2) and (Ranking[1].Rank = 3) and
    (Ranking[2].Rank = 1) and (Ranking[3].Rank = 2),
    'Rank relative to the baseline, permit over 100 percent, and tie equal ratios');
  Check(Length(RankPartyPerformance([5460], nil)) = 0, 'Require a baseline for every singer');
  Check(Length(RankPartyPerformance([5460], TPartyPerformanceBaselines.Create(0))) = 0,
    'Reject a zero baseline');

  Candidate := MakePartyRoundResult(0, prkSinging, [5460, 7407, 4200, 4550], Ranking, proCompleted);
  Candidate.PerformanceBaselines := Baselines;
  Stored := Default(TPartyRoundResult);
  Check(TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Commit relative placement');
  Baselines[0] := 3000;
  Check((Stored.PerformanceBaselines[0] = 6000) and (Stored.RawScores[0] = 5460),
    'Keep the original baseline and raw score in results');
end;

function FirstDraw: double;
begin
  Result := 0;
end;

procedure CheckChoirAndSharedPhrases;
var
  Chart: TPartyCueChart;
  Timeline: TPartyPhraseCues;
  Samples: TPartyChoirSamples;
  Credit: TPartyChoirCredit;
  Totals: TPartySharedScores;
  Index: integer;
begin
  SetLength(Chart, 3);
  for Index := 0 to High(Chart) do
  begin
    Chart[Index].First := 5 + Index * 5;
    Chart[Index].Last := Chart[Index].First + 2;
    Chart[Index].Scored := true;
  end;
  Chart[0].Lyric := 'Sing, together!';
  Chart[1].Lyric := 'SING together';
  Chart[2].Lyric := 'Golden';
  Chart[2].Golden := true;
  Timeline := PlanPartyPhrases(Chart, @FirstDraw, false, false);
  Check((Length(Timeline) = 1) and (Timeline[0].Line = 1),
    'Choir prefers a familiar version of a repeated refrain over a golden line');
  Check((PartyCueAt(Timeline, 8.24) = pcpNone) and (PartyCueAt(Timeline, 8.25) = pcpReady) and
    (PartyCueAt(Timeline, 10) = pcpSing) and (PartyCueAt(Timeline, 12) = pcpNone),
    'Choir warns 1.75 seconds ahead, sings at the phrase start and clears at the end');
  Timeline := PlanPartyPhrases(Chart, @FirstDraw, true, false);
  Check((Length(Timeline) = 2) and (Timeline[0].Line = 0) and (Timeline[1].Line = 1),
    'Shared lines keep both non-overlapping refrains');

  SetLength(Chart[1].Notes, 1);
  Chart[1].Notes[0].First := 10.1;
  Chart[1].Notes[0].Last := 10.4;
  Chart[1].Notes[0].Tone := 21;
  Timeline := PlanPartyPhrases(Chart, @FirstDraw, false, true);
  Samples := BuildPartyChoirSamples(Chart, Timeline);
  Check((Length(Samples) = 1) and (Abs(Samples[0].Time - 10.25) < 0.00001) and
    (Samples[0].Tone = 21), 'Pitch samples follow the real note window of the assigned track');

  Credit.Start(2, 2);
  Check(not Credit.Settle(1, 2), 'Do not credit a sample before the preceding sample');
  Check(Credit.Settle(0, 2) and (Credit.Points = 250), 'Two phones contribute against all scheduled samples');
  Check(not Credit.Settle(0, 2), 'The same sample cannot be credited twice');
  Check(Credit.Settle(1, 1) and (Credit.Points = 375), 'Disconnected phones stay in the denominator');
  Credit.Valid := false;
  Check(Credit.Points = 0, 'A playback revision change clears the scored choir bonus');
  Check(ChoirCaptureMatches(20, 110, 9, 21) and not ChoirCaptureMatches(100, 100, 9, 21) and
    not ChoirCaptureMatches(-1, 300, 9, 21) and not ChoirCaptureMatches(20, 110, 8, 21),
    'Require host-measured pitch above the ambient floor for eligible phone samples');

  SetLength(Totals, 2);
  Check(SettlePartySharedPhrase(Totals, 2, false, [100, -1, 200, -1]),
    'A solo phrase scores only the lead singer per team');
  Check(not SettlePartySharedPhrase(Totals, 2, true, [100, 200, 300, -1]) and
    (Totals[0] = 100) and (Totals[1] = 200), 'A shared phrase requires every lane, with no partial credit');
  Check(SettlePartySharedPhrase(Totals, 2, true, [99.5, 200, 300, 400]) and
    (Totals[0] = 249.75) and (Totals[1] = 550), 'Shared phrases average exact lane scores before rounding');
end;

begin
  CheckCustomRound;
  CheckRapidTapRound;
  CheckPersonalPerformance;
  CheckLegacyRules;
  CheckChoirAndSharedPhrases;
  WriteLn('Party round results passed');
end.
