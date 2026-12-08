program TestPartyPitchTapToe;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, UPartyPitchTapToe, UPartyRoundResults;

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

procedure PlayTile(Board: TPitchTapToeBoard; Tile, Id: integer; Winner: TPitchTapToeTeam);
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
  Board: TPitchTapToeBoard;
  Round: TPartyRoundResult;
  I: integer;
begin
  Board := TPitchTapToeBoard.Create;
  try
    Check((Board.Turn = ptFirstTeam) and not Board.Finished and (Board.PendingTile < 0), 'New board');
    Check(not Board.TrySelectTile(ptSecondTeam, 0, 0), 'Only the current team can pick');
    Check(not Board.TrySelectTile(ptFirstTeam, -1, 0) and
      not Board.TrySelectTile(ptFirstTeam, PitchTapToeTileCount, 0), 'Out-of-range tiles are rejected');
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
  Lines: array[0..7, 0..2] of TPitchTapToeTile = ((0, 1, 2), (3, 4, 5), (6, 7, 8),
    (0, 3, 6), (1, 4, 7), (2, 5, 8), (0, 4, 8), (2, 4, 6));
var
  Board: TPitchTapToeBoard;
  Team: TPitchTapToeTeam;
  Line, Index: integer;
begin
  for Team := ptFirstTeam to ptSecondTeam do
    for Line := 0 to High(Lines) do
    begin
      Board := TPitchTapToeBoard.Create;
      try
        for Index := 0 to 2 do PlayTile(Board, Lines[Line, Index], Index, Team);
        Check(Board.Finished and (Board.Winner = Team), 'Three in any line wins');
        Check(not Board.TrySelectTile(Board.Turn, 0, 3), 'The completed board cannot start another song');
      finally
        Board.Free;
      end;
    end;
end;

procedure CheckFullBoard(const Teams: array of TPitchTapToeTeam; Winner: TPitchTapToeTeam);
var
  Board: TPitchTapToeBoard;
  Tile: integer;
begin
  Board := TPitchTapToeBoard.Create;
  try
    for Tile := Low(TPitchTapToeTile) to High(TPitchTapToeTile) do
      PlayTile(Board, Tile, Tile, Teams[Tile]);
    Check(Board.Finished and (Board.Winner = Winner), 'Full board returns the line winner or a draw');
  finally
    Board.Free;
  end;
end;

begin
  CheckTurnAndRoundIdentity;
  CheckWinningLines;
  CheckFullBoard([ptFirstTeam, ptFirstTeam, ptSecondTeam, ptSecondTeam, ptSecondTeam, ptFirstTeam,
    ptFirstTeam, ptSecondTeam, ptFirstTeam], ptUnclaimed);
  CheckFullBoard([ptFirstTeam, ptSecondTeam, ptFirstTeam, ptSecondTeam, ptFirstTeam, ptSecondTeam,
    ptSecondTeam, ptFirstTeam, ptFirstTeam], ptFirstTeam);
  WriteLn('Pitch Tap Toe board tests passed');
end.
