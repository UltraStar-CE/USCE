program TestPartyTicTacToe;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, UPartyTicTacToe, UPartyRoundResults;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

function SingingResult(Id, A, B: integer): TPartyRoundResult;
var
  Candidate: TPartyRoundResult;
begin
  Result := Default(TPartyRoundResult);
  Candidate := MakePartyRoundResult(Id, prkSinging, [A, B], RankPartyScores([A, B], prmDense), proCompleted);
  Check(TryCommitPartyRound(Result, Id, prkSinging, Candidate), 'Commit the singing result');
end;

procedure PlayTile(Board: TTicTacToeBoard; Tile, Id: integer; Winner: TTicTacToeTeam);
var
  Outcome: TPartyRoundResult;
begin
  Outcome := SingingResult(Id, Ord(Winner = ptFirstTeam), Ord(Winner = ptSecondTeam));
  Check(Board.TrySelectTile(Board.Turn, Tile, Id), 'Select an open tile');
  Check(Board.TryApplyRound(Outcome), 'Apply the completed song');
  Check(Board.Owner[Tile] = Winner, 'The winner claims only the selected tile');
end;

procedure CheckTurnAndRoundIdentity;
var
  Board: TTicTacToeBoard;
  Round: TPartyRoundResult;
  I: integer;
begin
  Board := TTicTacToeBoard.Create;
  try
    Check((Board.Turn = ptFirstTeam) and not Board.Finished and (Board.PendingTile < 0), 'New board');
    Check(not Board.TrySelectTile(ptSecondTeam, 0, 0), 'Only the current team can pick');
    Check(not Board.TrySelectTile(ptFirstTeam, -1, 0) and
      not Board.TrySelectTile(ptFirstTeam, TicTacToeTileCount, 0), 'Out-of-range tiles are rejected');
    Check(not Board.TryApplyRound(SingingResult(0, 2, 1)), 'Without a tile no song can be applied');
    Check(Board.TrySelectTile(ptFirstTeam, 0, 0), 'First selection');
    Check((Board.PendingTile = 0) and (Board.Owner[0] = ptUnclaimed), 'Selection reserves but does not claim');
    Check(not Board.TrySelectTile(ptFirstTeam, 1, 1), 'Cannot change a tile during a song');
    Check(not Board.TryApplyRound(SingingResult(1, 2, 1)), 'Different round is ignored');
    Check(not Board.TryApplyRound(MakePartyQuizRoundResult(0, [2, 1])), 'Quiz result is ignored');
    Round := SingingResult(0, 2, 1);
    Round.Ranking[1].Team := 0;
    Check(not Board.TryApplyRound(Round) and (Board.PendingTile = 0), 'Duplicate team ranking is ignored');
    Round := MakePartyRoundResult(0, prkSinging, [], nil, proVoid);
    Check(Board.TryApplyRound(Round) and (Board.Turn = ptFirstTeam) and
      (Board.PendingTile < 0) and (Board.Owner[0] = ptUnclaimed), 'Abort releases the tile without passing the turn');
    Check(not Board.TrySelectTile(ptFirstTeam, 0, 0), 'Resolved round ID cannot be reused');
    for I := 1 to 12 do
      PlayTile(Board, 0, I, ptUnclaimed);
    Check(not Board.Finished and (Board.Turn = ptFirstTeam), 'Tied songs pass the turn without filling the board');
    PlayTile(Board, 0, 13, ptSecondTeam);
    Check(Board.Turn = ptSecondTeam, 'The song winner need not be the picker');
    Check(not Board.TrySelectTile(Board.Turn, 0, 14), 'Claimed tiles cannot be selected');
    Check(Board.TrySelectTile(Board.Turn, 1, 14), 'Start the next song');
    Check(not Board.TryApplyRound(SingingResult(13, 1, 2)), 'A duplicate result cannot claim a different tile');
    Round := SingingResult(14, 1, 2);
    with Round.Ranking[0] do begin Team := 1; Rank := 1; end;
    with Round.Ranking[1] do begin Team := 0; Rank := 2; end;
    Check(Board.TryApplyRound(Round) and (Board.Owner[1] = ptSecondTeam), 'Rankings follow team IDs, not row order');
  finally
    Board.Free;
  end;
end;

procedure CheckWinningLines;
const
  Lines: array[0..7, 0..2] of TTicTacToeTile = ((0, 1, 2), (3, 4, 5), (6, 7, 8),
    (0, 3, 6), (1, 4, 7), (2, 5, 8), (0, 4, 8), (2, 4, 6));
var
  Board: TTicTacToeBoard;
  Team: TTicTacToeTeam;
  Line, Index: integer;
begin
  for Team := ptFirstTeam to ptSecondTeam do
    for Line := 0 to High(Lines) do
    begin
      Board := TTicTacToeBoard.Create;
      try
        for Index := 0 to 2 do PlayTile(Board, Lines[Line, Index], Index, Team);
        Check(Board.Finished and (Board.Winner = Team), 'Three in any line wins');
        Check(not Board.TrySelectTile(Board.Turn, 0, 3), 'The completed board cannot start another song');
      finally
        Board.Free;
      end;
    end;
end;

procedure CheckFullBoard(const Teams: array of TTicTacToeTeam; Winner: TTicTacToeTeam);
var
  Board: TTicTacToeBoard;
  Tile: integer;
begin
  Board := TTicTacToeBoard.Create;
  try
    for Tile := Low(TTicTacToeTile) to High(TTicTacToeTile) do
      PlayTile(Board, Tile, Tile, Teams[Tile]);
    Check(Board.Finished and (Board.Winner = Winner), 'Full board returns the line winner or a draw');
  finally
    Board.Free;
  end;
end;

procedure CheckPersonalPerformance;
var
  Board: TTicTacToeBoard;
  Candidate, Stored: TPartyRoundResult;
  Baselines: TPartyPerformanceBaselines;
begin
  Board := TTicTacToeBoard.Create;
  try
    Check(Board.TrySelectTile(ptFirstTeam, 0, 0), 'Choose a performance tile');
    Baselines := TPartyPerformanceBaselines.Create(6000, 9000);
    Candidate := MakePartyRoundResult(0, prkSinging, [5460, 7407],
      RankPartyPerformance([5460, 7407], Baselines), proCompleted);
    Candidate.PerformanceBaselines := Baselines;
    Stored := Default(TPartyRoundResult);
    Check(TryCommitPartyRound(Stored, 0, prkSinging, Candidate), 'Commit relative ranking');
    Check(Board.TryApplyRound(Stored), 'Apply relative ranking');
    Check(Board.Owner[0] = ptFirstTeam, '91% beats 82.3% despite the lower raw score');
    Check((Stored.RawScores[0] = 5460) and (Stored.RawScores[1] = 7407), 'Preserve raw scores');
    Check(Board.TrySelectTile(ptSecondTeam, 1, 1), 'Choose an ordinary duel tile');
    Check(Board.TryApplyRound(SingingResult(1, 5460, 7407)), 'Apply ordinary ranking');
    Check(Board.Owner[1] = ptSecondTeam, 'Ordinary duels use raw scores');
  finally
    Board.Free;
  end;
end;

begin
  CheckPersonalPerformance;
  CheckTurnAndRoundIdentity;
  CheckWinningLines;
  CheckFullBoard([ptFirstTeam, ptFirstTeam, ptSecondTeam, ptSecondTeam, ptSecondTeam, ptFirstTeam,
    ptFirstTeam, ptSecondTeam, ptFirstTeam], ptUnclaimed);
  CheckFullBoard([ptFirstTeam, ptSecondTeam, ptFirstTeam, ptSecondTeam, ptFirstTeam, ptSecondTeam,
    ptSecondTeam, ptFirstTeam, ptFirstTeam], ptFirstTeam);
  WriteLn('Tic Tac Toe board tests passed');
end.
