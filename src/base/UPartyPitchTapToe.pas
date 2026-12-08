unit UPartyPitchTapToe;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyRoundResults;

const
  PitchTapToeTileCount = 9;

type
  TPitchTapToeTeam = (ptUnclaimed, ptFirstTeam, ptSecondTeam);
  TPitchTapToeTile = 0..PitchTapToeTileCount - 1;

  TPitchTapToeBoard = class
  private
    FOwners: array[TPitchTapToeTile] of TPitchTapToeTeam;
    FTurn, FWinner: TPitchTapToeTeam;
    FPendingTile, FPendingRound, FLastRound, FClaimedCount: integer;
    function GetOwner(Tile: TPitchTapToeTile): TPitchTapToeTeam;
    function HasLine(Team: TPitchTapToeTeam): boolean;
    function GetFinished: boolean;
  public
    constructor Create;
    function TrySelectTile(Team: TPitchTapToeTeam; Tile, RoundId: integer): boolean;
    function TryApplyRound(const Round: TPartyRoundResult): boolean;
    property Owner[Tile: TPitchTapToeTile]: TPitchTapToeTeam read GetOwner;
    property Turn: TPitchTapToeTeam read FTurn;
    property PendingTile: integer read FPendingTile;
    property Winner: TPitchTapToeTeam read FWinner;
    property Finished: boolean read GetFinished;
  end;

implementation

constructor TPitchTapToeBoard.Create;
begin
  inherited Create;
  FTurn := ptFirstTeam;
  FPendingTile := -1;
  FPendingRound := -1;
  FLastRound := -1;
end;

function TPitchTapToeBoard.GetOwner(Tile: TPitchTapToeTile): TPitchTapToeTeam;
begin
  Result := FOwners[Tile];
end;

function TPitchTapToeBoard.HasLine(Team: TPitchTapToeTeam): boolean;
const
  Lines: array[0..7, 0..2] of TPitchTapToeTile = ((0, 1, 2), (3, 4, 5), (6, 7, 8),
    (0, 3, 6), (1, 4, 7), (2, 5, 8), (0, 4, 8), (2, 4, 6));
var
  Line: integer;
begin
  for Line := 0 to High(Lines) do
    if (FOwners[Lines[Line, 0]] = Team) and (FOwners[Lines[Line, 1]] = Team) and
      (FOwners[Lines[Line, 2]] = Team) then Exit(true);
  Result := false;
end;

function TPitchTapToeBoard.GetFinished: boolean;
begin
  Result := (FWinner <> ptUnclaimed) or (FClaimedCount = PitchTapToeTileCount);
end;

function TPitchTapToeBoard.TrySelectTile(Team: TPitchTapToeTeam; Tile, RoundId: integer): boolean;
begin
  Result := false;
  if Finished or (Team <> FTurn) or (FPendingTile >= 0) or (RoundId <= FLastRound) then Exit;
  if (Tile < Low(TPitchTapToeTile)) or (Tile > High(TPitchTapToeTile)) then Exit;
  if FOwners[Tile] <> ptUnclaimed then Exit;
  FPendingTile := Tile;
  FPendingRound := RoundId;
  Result := true;
end;

function TPitchTapToeBoard.TryApplyRound(const Round: TPartyRoundResult): boolean;
var
  Entry: TParty_TeamRanking;
  Rank: array[0..1] of integer;
  WinningTeam: TPitchTapToeTeam;
begin
  Result := false;
  if (FPendingTile < 0) or (Round.Id <> FPendingRound) or (Round.Kind <> prkSinging) or
    (Round.Outcome = proPending) then Exit;

  WinningTeam := ptUnclaimed;
  if Round.Outcome = proCompleted then
  begin
    if Length(Round.Ranking) <> Length(Rank) then Exit;
    FillChar(Rank, SizeOf(Rank), 0);
    for Entry in Round.Ranking do
    begin
      if (Entry.Team < Low(Rank)) or (Entry.Team > High(Rank)) then Exit;
      if (Entry.Rank < 1) or (Entry.Rank > 2) or (Rank[Entry.Team] <> 0) then Exit;
      Rank[Entry.Team] := Entry.Rank;
    end;
    if (Rank[0] <> 1) and (Rank[1] <> 1) then Exit;
    if Rank[0] < Rank[1] then WinningTeam := ptFirstTeam
    else if Rank[1] < Rank[0] then WinningTeam := ptSecondTeam;
  end;

  if WinningTeam <> ptUnclaimed then
  begin
    FOwners[FPendingTile] := WinningTeam;
    Inc(FClaimedCount);
    if HasLine(WinningTeam) then FWinner := WinningTeam;
  end;
  // Only a completed song passes the turn. An aborted song leaves the picker
  // and tile unchanged so the team can choose a tile again for a new song.
  if (Round.Outcome = proCompleted) and not Finished then
    if FTurn = ptFirstTeam then FTurn := ptSecondTeam else FTurn := ptFirstTeam;
  FLastRound := FPendingRound;
  FPendingTile := -1;
  FPendingRound := -1;
  Result := true;
end;

end.
