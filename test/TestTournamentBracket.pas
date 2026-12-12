program TournamentBracketTest;

{$mode delphi}

uses SysUtils, UPartyTournament, UPartyRoundResults;

procedure Seed(Game: TPartyTournament; Count: integer);
var I: integer; Names: array of UTF8String;
begin
  SetLength(Names, Count);
  for I := 0 to High(Names) do Names[I] := 'Singer ' + IntToStr(I + 1);
  Game.SeedTeams(Names);
end;

procedure CheckTournament(Count, Winners: integer);
var
  Game: TPartyTournament;
  Live: set of byte;
  I, A, B, Loser, LastPhase: integer;
begin
  Game := TPartyTournament.Create;
  try
    Seed(Game, Count);
    for I := Low(Game.Rounds) to High(Game.Rounds) do Game.Rounds[I] := 3;
    Live := [];
    for I := 0 to Count - 1 do Include(Live, BracketSeedOrder[I]);
    LastPhase := 0;
    for I := 1 to Count - 1 do
    begin
      Game.SelectNextPair;
      A := Game.Next.Player1;
      B := Game.Next.Player2;
      if (A < 0) or (B < 0) or not (A in Live) or not (B in Live) or (A = B) then
        raise Exception.Create('Invalid or repeated pairing');
      if (Game.Phase < LastPhase) or ((A shr Game.Phase) xor (B shr Game.Phase) <> 1) then
        raise Exception.Create('Players came from the wrong bracket halves');
      LastPhase := Game.Phase;
      if (Game.Next.NamePlayer1 = '') or (Game.Next.NamePlayer2 = '') or
        (Game.Next.NamePlayer1 = Game.Next.NamePlayer2) or
        (Game.Next.NamePlayer1 <> Game.TeamName(A)) or (Game.Next.NamePlayer2 <> Game.TeamName(B)) then
        raise Exception.Create('Bracket did not keep singer names on their teams');
      Game.RecordRound(MakePartyRoundResult(0, prkSinging, [9999, 0], nil, proVoid));
      Game.RecordRound(MakePartyRoundResult(0, prkSinging, [7000, 7000], nil, proCompleted));
      if (Game.Wins(Game.Phase, A) <> 0) or (Game.Wins(Game.Phase, B) <> 0) then
        raise Exception.Create('Tie or unfinished song counted as a win');
      if (Winners and 1) = 0 then Loser := A else Loser := B;
      Winners := Winners shr 1;
      if Loser = A then Game.RecordRound(MakePartyRoundResult(0, prkSinging, [7000, 9000], nil, proCompleted))
      else Game.RecordRound(MakePartyRoundResult(0, prkSinging, [9000, 7000], nil, proCompleted));
      if Game.TournamentFinish or (Length(Game.EliminatedPlayers) <> I - 1) then
        raise Exception.Create('Best of three ended after one win');
      if Loser = A then Game.RecordRound(MakePartyRoundResult(0, prkSinging, [7999, 8000], nil, proCompleted))
      else Game.RecordRound(MakePartyRoundResult(0, prkSinging, [8000, 7999], nil, proCompleted));
      Exclude(Live, Loser);
      if I = Count - 1 then
      begin
        if Game.Phase <> 3 then raise Exception.Create('Missing final');
        if not Game.TournamentFinish or (Game.Winner <> Game.TeamName(A + B - Loser)) then
          raise Exception.Create('Wrong final winner');
        Game.SelectNextPair;
        if (Game.Next.Player1 <> A) or (Game.Next.Player2 <> B) then
          raise Exception.Create('Finished final changed');
      end
      else begin
        if (Length(Game.EliminatedPlayers) <> I) or (Game.EliminatedPlayers[I - 1] <> Loser) then
          raise Exception.Create('Wrong player eliminated');
      end;
    end;
  finally
    Game.Free;
  end;
end;

var Count, Winners, I: integer; Game: TPartyTournament;
begin
  for Count := 2 to 16 do
    for Winners := 0 to (1 shl (Count - 1)) - 1 do CheckTournament(Count, Winners);
  Game := TPartyTournament.Create;
  try
    Seed(Game, 16);
    for I := 0 to 15 do
    begin
      Game.SelectNextPair;
      if (Game.Phase <> 0) or (Game.Next.Player1 <> 2 * (I mod 8)) then
        raise Exception.Create('Unfinished series failed to rotate');
      Game.LastPlayer := Game.Next.Player2;
    end;
  finally
    Game.Free;
  end;
  WriteLn('PASS: every winner combination for 2..16 entrants and unfinished series');
end.
