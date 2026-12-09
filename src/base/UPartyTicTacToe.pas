unit UPartyTicTacToe;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyRoundResults;

const
  TicTacToeTileCount = 9;
  TicTacToeTeamCount = 2;

type
  TTicTacToeTeam = (ptUnclaimed, ptFirstTeam, ptSecondTeam);
  TTicTacToeTile = 0..TicTacToeTileCount - 1;

  TTicTacToeBoard = class
  private
    FOwners: array[TTicTacToeTile] of TTicTacToeTeam;
    FTurn, FWinner: TTicTacToeTeam;
    FPendingTile, FPendingRound, FLastRound, FClaimedCount: integer;
    function GetOwner(Tile: TTicTacToeTile): TTicTacToeTeam;
    function HasLine(Team: TTicTacToeTeam): boolean;
    function GetFinished: boolean;
  public
    constructor Create;
    function TrySelectTile(Team: TTicTacToeTeam; Tile, RoundId: integer): boolean;
    function TryApplyRound(const Round: TPartyRoundResult): boolean;
    property Owner[Tile: TTicTacToeTile]: TTicTacToeTeam read GetOwner;
    property Turn: TTicTacToeTeam read FTurn;
    property PendingTile: integer read FPendingTile;
    property Winner: TTicTacToeTeam read FWinner;
    property Finished: boolean read GetFinished;
  end;

implementation

constructor TTicTacToeBoard.Create;
begin
  inherited Create;
  FTurn := ptFirstTeam;
  FPendingTile := -1;
  FPendingRound := -1;
  FLastRound := -1;
end;

function TTicTacToeBoard.GetOwner(Tile: TTicTacToeTile): TTicTacToeTeam;
begin
  Result := FOwners[Tile];
end;

function TTicTacToeBoard.HasLine(Team: TTicTacToeTeam): boolean;
const
  Lines: array[0..7, 0..2] of TTicTacToeTile = ((0, 1, 2), (3, 4, 5), (6, 7, 8),
    (0, 3, 6), (1, 4, 7), (2, 5, 8), (0, 4, 8), (2, 4, 6));
var
  Line: integer;
begin
  for Line := 0 to High(Lines) do
    if (FOwners[Lines[Line, 0]] = Team) and (FOwners[Lines[Line, 1]] = Team) and
      (FOwners[Lines[Line, 2]] = Team) then Exit(true);
  Result := false;
end;

function TTicTacToeBoard.GetFinished: boolean;
begin
  Result := (FWinner <> ptUnclaimed) or (FClaimedCount = TicTacToeTileCount);
end;

function TTicTacToeBoard.TrySelectTile(Team: TTicTacToeTeam; Tile, RoundId: integer): boolean;
begin
  Result := false;
  if Finished or (Team <> FTurn) or (FPendingTile >= 0) or (RoundId <= FLastRound) then Exit;
  if (Tile < Low(TTicTacToeTile)) or (Tile > High(TTicTacToeTile)) then Exit;
  if FOwners[Tile] <> ptUnclaimed then Exit;
  FPendingTile := Tile;
  FPendingRound := RoundId;
  Result := true;
end;

function TTicTacToeBoard.TryApplyRound(const Round: TPartyRoundResult): boolean;
var
  Entry: TParty_TeamRanking;
  Rank: array[0..1] of integer;
  WinningTeam: TTicTacToeTeam;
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
