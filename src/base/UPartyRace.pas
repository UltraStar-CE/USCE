unit UPartyRace;

{$IFDEF FPC}
  {$MODE OBJFPC}
{$ENDIF}

interface

uses UPartyRoundResults;

const
  PartyRaceFull = 10000;

type
  TPartyRaceScores = array of integer;

  TPartyRaceCheckpoint = record
    EndBeat: integer;
    Scores: TPartyRaceScores;
  end;

  TPartyRace = record
    Target, Cues: integer;
    Handicap, LegacyRanking: boolean;
    Points: TPartyRaceScores;
    Ranking: AParty_TeamRanking;
    Pending: array of TPartyRaceCheckpoint;
    Evaluated: boolean;
  end;

procedure QueueRaceCheckpoint(var Race: TPartyRace; EndBeat: integer; const Scores: TPartyRaceScores);
function ApplyRaceCheckpoint(var Race: TPartyRace; Voices: integer): TPartyRaceScores; overload;
function ApplyRaceCheckpoint(var Race: TPartyRace; Voices: integer;
  const Eliminated: array of integer): TPartyRaceScores; overload;
function PartyRaceTargetReached(const Scores: TPartyRaceScores; Target: integer): boolean;
function RankPartyRace(const Scores: TPartyRaceScores; Target: integer; LegacyRanking: boolean): AParty_TeamRanking;

implementation

uses Math;

procedure QueueRaceCheckpoint(var Race: TPartyRace; EndBeat: integer; const Scores: TPartyRaceScores);
var
  Index, Team, Last: integer;
begin
  Index := 0;
  while (Index < Length(Race.Pending)) and (Race.Pending[Index].EndBeat < EndBeat) do Inc(Index);
  if (Index < Length(Race.Pending)) and (Race.Pending[Index].EndBeat = EndBeat) then
  begin
    for Team := 0 to High(Scores) do Inc(Race.Pending[Index].Scores[Team], Scores[Team]);
    Exit;
  end;
  Last := Length(Race.Pending);
  SetLength(Race.Pending, Last + 1);
  while Last > Index do
  begin
    Race.Pending[Last] := Race.Pending[Last - 1];
    Dec(Last);
  end;
  Race.Pending[Index].EndBeat := EndBeat;
  Race.Pending[Index].Scores := Copy(Scores);
end;

function ApplyRaceCheckpoint(var Race: TPartyRace; Voices: integer): TPartyRaceScores;
begin
  Result := ApplyRaceCheckpoint(Race, Voices, []);
end;

function ApplyRaceCheckpoint(var Race: TPartyRace; Voices: integer;
  const Eliminated: array of integer): TPartyRaceScores;
var
  Team, Leader, Lead, Rate: integer;
begin
  Leader := -1;
  Lead := -1;
  for Team := 0 to High(Race.Points) do
  begin
    if (Team <= High(Eliminated)) and (Eliminated[Team] > 0) then Continue;
    if Race.Points[Team] > Lead then
    begin
      Leader := Team;
      Lead := Race.Points[Team];
    end
    else if Race.Points[Team] = Lead then
      Leader := -1;
  end;

  Result := nil;
  SetLength(Result, Length(Race.Points));
  for Team := 0 to High(Result) do
  begin
    Rate := 10 - Ord(Team = Leader);
    Inc(Race.Points[Team], Rate * Race.Pending[0].Scores[Team]);
    Result[Team] := Race.Points[Team] div (10 * Voices);
  end;
  Delete(Race.Pending, 0, 1);
  Race.Evaluated := true;
end;

function PartyRaceTargetReached(const Scores: TPartyRaceScores; Target: integer): boolean;
var
  Score: integer;
begin
  if Target < PartyRaceFull then
    for Score in Scores do
      if Score >= Target then Exit(true);
  Result := false;
end;

function RankPartyRace(const Scores: TPartyRaceScores; Target: integer; LegacyRanking: boolean): AParty_TeamRanking;
var
  Team: integer;
  Levels: TPartyRaceScores;
begin
  if LegacyRanking then
  begin
    Result := nil;
    SetLength(Result, Length(Scores));
    for Team := 0 to High(Scores) do
    begin
      Result[Team].Team := Team;
      if Scores[Team] >= Target then Result[Team].Rank := 1
      else Result[Team].Rank := Length(Scores);
    end;
    Exit;
  end;
  if Target = PartyRaceFull then Exit(RankPartyScores(Scores, prmDense));
  Levels := Copy(Scores);
  for Team := 0 to High(Levels) do Levels[Team] := Min(Levels[Team], Target);
  Result := RankPartyScores(Levels, prmDense);
end;

end.
