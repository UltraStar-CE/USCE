unit UChallengeGroups;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

const
  ChallengeMinHeatSize = 3;
  ChallengeMaxHeatSize = 24;
  ChallengeMaxEntrants = 24;

type
  TChallengeEntrants = array of integer;

  TChallengeHeat = record
    Id: integer;       // One-based within the configured stage.
    Cycle: integer;    // Each entrant appears exactly once per cycle.
    Entrants: TChallengeEntrants; // Zero-based seed indices, in singer slot order.
  end;

  TChallengeStanding = record
    Entrant: integer;
    Points: Int64;
    Rank: integer;
    Played: integer;
  end;
  TChallengeStandings = array of TChallengeStanding;

  TChallengeGroups = class
  private
    FStandings: TChallengeStandings;
    FCycleCount, FHeatsPerCycle, FCompletedHeats, FHeatCount: integer;
    function GetFinished: boolean;
  public
    function Configure(EntrantCount, TargetHeatSize, Cycles: integer): boolean;
    function CurrentHeat(out Heat: TChallengeHeat): boolean;
    function RecordHeat(HeatId: integer; const Scores: array of integer; SungToEnd: boolean): boolean;
    function Standings: TChallengeStandings;
    property CycleCount: integer read FCycleCount;
    property HeatsPerCycle: integer read FHeatsPerCycle;
    property HeatCount: integer read FHeatCount;
    property CompletedHeats: integer read FCompletedHeats;
    property Finished: boolean read GetFinished;
  end;

implementation

function TChallengeGroups.Configure(EntrantCount, TargetHeatSize, Cycles: integer): boolean;
var
  Index, NewHeatsPerCycle: integer;
begin
  Result := false;
  if (EntrantCount < ChallengeMinHeatSize) or (EntrantCount > ChallengeMaxEntrants) or
     (TargetHeatSize < ChallengeMinHeatSize) or (TargetHeatSize > ChallengeMaxHeatSize) or
     (Cycles < 1) then Exit;
  NewHeatsPerCycle := (EntrantCount + TargetHeatSize - 1) div TargetHeatSize;
  if Cycles > High(integer) div NewHeatsPerCycle then Exit;

  FStandings := nil;
  SetLength(FStandings, EntrantCount);
  for Index := 0 to High(FStandings) do FStandings[Index].Entrant := Index;
  FCycleCount := Cycles;
  FHeatsPerCycle := NewHeatsPerCycle;
  FHeatCount := Cycles * NewHeatsPerCycle;
  FCompletedHeats := 0;
  Result := true;
end;

function TChallengeGroups.GetFinished: boolean;
begin
  Result := (FHeatCount > 0) and (FCompletedHeats = FHeatCount);
end;

function TChallengeGroups.CurrentHeat(out Heat: TChallengeHeat): boolean;
var
  CycleIndex, HeatIndex, BaseSize, Extra, First, Size, Index, Count: integer;
begin
  Heat := Default(TChallengeHeat);
  Result := (FHeatCount > 0) and not Finished;
  if not Result then Exit;
  Count := Length(FStandings);
  CycleIndex := FCompletedHeats div FHeatsPerCycle;
  HeatIndex := FCompletedHeats mod FHeatsPerCycle;
  BaseSize := Count div FHeatsPerCycle;
  Extra := Count mod FHeatsPerCycle;

  // Keep heat sizes within one singer of each other. Rotate the seed order
  // between cycles so the extra slots do not always go to the same entrants.
  First := HeatIndex * BaseSize + CycleIndex mod Count;
  if HeatIndex < Extra then
  begin
    Inc(First, HeatIndex);
    Size := BaseSize + 1;
  end
  else
  begin
    Inc(First, Extra);
    Size := BaseSize;
  end;
  Heat.Id := FCompletedHeats + 1;
  Heat.Cycle := CycleIndex + 1;
  SetLength(Heat.Entrants, Size);
  for Index := 0 to High(Heat.Entrants) do Heat.Entrants[Index] := (First + Index) mod Count;
end;

function TChallengeGroups.RecordHeat(HeatId: integer; const Scores: array of integer; SungToEnd: boolean): boolean;
var
  Heat: TChallengeHeat;
  Index, Other, Rank, Entrant: integer;
begin
  Result := false;
  if not SungToEnd or not CurrentHeat(Heat) or (Heat.Id <> HeatId) or
     (Length(Scores) <> Length(Heat.Entrants)) then Exit;
  for Index := 0 to High(Scores) do
    if Scores[Index] < 0 then Exit;

  for Index := 0 to High(Scores) do
  begin
    Rank := 1;
    for Other := 0 to High(Scores) do
      if Scores[Other] > Scores[Index] then Inc(Rank);
    Entrant := Heat.Entrants[Index];
    Inc(FStandings[Entrant].Played);
    case Rank of
      1: Inc(FStandings[Entrant].Points, 3);
      2, 3: Inc(FStandings[Entrant].Points);
    end;
  end;
  Inc(FCompletedHeats);
  Result := true;
end;

function TChallengeGroups.Standings: TChallengeStandings;
var
  Index, InsertAt: integer;
  Entry: TChallengeStanding;
begin
  Result := Copy(FStandings);
  for Index := 1 to High(Result) do
  begin
    Entry := Result[Index];
    InsertAt := Index;
    while (InsertAt > 0) and (Result[InsertAt - 1].Points < Entry.Points) do
    begin
      Result[InsertAt] := Result[InsertAt - 1];
      Dec(InsertAt);
    end;
    Result[InsertAt] := Entry;
  end;
  if Length(Result) = 0 then Exit;
  Result[0].Rank := 1;
  for Index := 1 to High(Result) do
    if Result[Index].Points = Result[Index - 1].Points then
      Result[Index].Rank := Result[Index - 1].Rank
    else
      Result[Index].Rank := Index + 1;
end;

end.
