program TournamentBracketTest;

{$mode delphi}

uses SysUtils, UPartyTournament;

procedure CheckTournament(Count, Winners: integer);
var
  Game: TPartyTournament;
  Live: set of byte;
  I, A, B, Loser, LastPhase: integer;
begin
  Game := TPartyTournament.Create;
  try
    Game.PlayersCount := Count;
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
      Game.LastPlayer := B;
      if (Winners and 1) = 0 then Loser := A else Loser := B;
      Winners := Winners shr 1;
      Exclude(Live, Loser);
      if I = Count - 1 then
      begin
        if Game.Phase <> 3 then raise Exception.Create('Missing final');
        Game.TournamentFinish := true;
        Game.SelectNextPair;
        if (Game.Next.Player1 <> A) or (Game.Next.Player2 <> B) then
          raise Exception.Create('Finished final changed');
      end
      else begin
        SetLength(Game.EliminatedPlayers, I);
        Game.EliminatedPlayers[I - 1] := Loser;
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
    Game.PlayersCount := 16;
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
