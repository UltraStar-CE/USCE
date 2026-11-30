unit UPartyLegacyRules;

// Hold the Line and its blind variant were contributed by the USDX Team.
// Hardcore and the 500/1000-point blind modes were contributed by flokuep.
// Short Song was contributed by flokuep and Deaf by nenuco.

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyRoundResults;

type
  TPartyLegacyRule = (plrNone, plrBlindLead, plrHoldRating, plrMissedLines, plrDeaf, plrShortSong);

  TPartyLegacyState = record
    Rule: TPartyLegacyRule;
    Threshold, NextLine, EliminationRound: integer;
    ShortSongEndBeat: integer;
    FullRatingBeat, RatingLimit: double;
    Reached: boolean;
    Muted: boolean;
    MuteDeadline: QWord;
    LastScores, Misses, Eliminated, LineEnds: TPartyRoundScores;
    procedure Start(NewRule: TPartyLegacyRule; NewThreshold: integer;
      const Scores, ScoredLineEnds: TPartyRoundScores; ChartEndBeat: integer);
    procedure Advance(Beat: double; const Scores: array of integer; const Ratings: array of double);
    function AdvanceMute(NowMs: QWord): boolean;
    function Ranking: AParty_TeamRanking;
  end;

function BlindLeadHiddenMask(const Scores: array of integer; Lead: integer): cardinal;

implementation

uses Math;

function BlindLeadHiddenMask(const Scores: array of integer; Lead: integer): cardinal;
var
  Team, Lowest: integer;
begin
  Result := 0;
  // The historical modes apply only with two or three opposing lanes.
  if (Length(Scores) < 2) or (Length(Scores) > 3) or (Lead <= 0) then Exit;
  Lowest := Scores[0];
  for Team := 1 to High(Scores) do Lowest := Min(Lowest, Scores[Team]);
  for Team := 0 to High(Scores) do
    if Scores[Team] - Lowest >= Lead then Result := Result or (cardinal(1) shl Team);
end;

procedure TPartyLegacyState.Start(NewRule: TPartyLegacyRule; NewThreshold: integer;
  const Scores, ScoredLineEnds: TPartyRoundScores; ChartEndBeat: integer);
var
  LineEnd: integer;
begin
  Self := Default(TPartyLegacyState);
  Rule := NewRule;
  Threshold := NewThreshold;
  if Rule = plrMissedLines then
  begin
    LastScores := Copy(Scores);
    LineEnds := Copy(ScoredLineEnds);
    SetLength(Misses, Length(Scores));
  end
  else if Rule = plrHoldRating then
  begin
    FullRatingBeat := ChartEndBeat * (Threshold / 100.0);
    SetLength(Eliminated, Length(Scores));
  end
  else if (Rule = plrShortSong) and (ChartEndBeat > 0) then
    for LineEnd in ScoredLineEnds do
      if LineEnd >= ChartEndBeat * 0.5 then
      begin
        ShortSongEndBeat := LineEnd;
        Break;
      end;
end;

function TPartyLegacyState.AdvanceMute(NowMs: QWord): boolean;
begin
  Result := false;
  if Rule <> plrDeaf then Exit;
  if MuteDeadline = 0 then
  begin
    // The original starts with one audible interval before it can mute.
    MuteDeadline := NowMs + (10 + Random(3) + Random(3)) * 1000;
    Exit;
  end;
  if NowMs < MuteDeadline then Exit;
  Muted := not Muted;
  if Muted then MuteDeadline := NowMs + (4 + Random(3)) * 1000
  else MuteDeadline := NowMs + (6 + Random(3)) * 1000;
  Result := true;
end;

procedure TPartyLegacyState.Advance(Beat: double; const Scores: array of integer;
  const Ratings: array of double);
var
  Team, Active: integer;
  Dismissed: boolean;
begin
  if Reached then Exit;
  case Rule of
    plrShortSong: Reached := (ShortSongEndBeat > 0) and (Beat >= ShortSongEndBeat);
    plrMissedLines:
      begin
        if (Length(Scores) <> 2) or (Length(LastScores) <> Length(Scores)) or
           (NextLine >= Length(LineEnds)) or (Beat < LineEnds[NextLine]) then Exit;
        Inc(NextLine);
        for Team := 0 to High(Scores) do
        begin
          if LastScores[Team] = Scores[Team] then Inc(Misses[Team]);
          LastScores[Team] := Scores[Team];
        end;
        Reached := (Max(Misses[0], Misses[1]) >= Threshold) and (Misses[0] <> Misses[1]);
      end;
    plrHoldRating:
      begin
        if (Length(Ratings) < 2) or (Length(Ratings) <> Length(Eliminated)) or
           (FullRatingBeat <= 0) then Exit;
        RatingLimit := EnsureRange(Beat / FullRatingBeat, 0.0, 1.0);
        Active := 0;
        Dismissed := false;
        for Team := 0 to High(Ratings) do
        begin
          if Eliminated[Team] <> 0 then Continue;
          if Ratings[Team] >= RatingLimit then Inc(Active)
          else
          begin
            Eliminated[Team] := EliminationRound + 1;
            Dismissed := true;
          end;
        end;
        if Dismissed then Inc(EliminationRound);
        Reached := Active <= 1;
      end;
  end;
end;

function TPartyLegacyState.Ranking: AParty_TeamRanking;
var
  Team: integer;
begin
  Result := nil;
  if not Reached then Exit;
  case Rule of
    plrMissedLines: Result := RankPartyScores([-Misses[0], -Misses[1]], prmDense);
    plrHoldRating:
      begin
        SetLength(Result, Length(Eliminated));
        for Team := 0 to High(Eliminated) do
        begin
          Result[Team].Team := Team;
          Result[Team].Rank := 1;
          if Eliminated[Team] > 0 then Result[Team].Rank := Length(Eliminated) - Eliminated[Team] + 1;
        end;
      end;
  end;
end;

end.
