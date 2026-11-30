program TournamentBracketTest;

{$mode delphi}

uses SysUtils, UChallengeGroups, UPartyTournament;

procedure CheckGroupEntry(Count, PageTwoCount: integer);
var
  First: integer;
  Tournament: TPartyTournament;
begin
  if (ChallengePageRange(Count, 0, First) <> 15) or (First <> 0) or
     (ChallengePageRange(Count, 1, First) <> PageTwoCount) or (First <> 15) then
    raise Exception.Create('Entrant pages must cover every index once');
  if ChallengeMinFormatSize(Count) <> ChallengeMinHeatSize then
    raise Exception.Create('Large rosters must use group heats');
  Tournament := TPartyTournament.Create;
  try
    Tournament.PlayersCount := Count;
    Tournament.SelectNextPair;
    if (Tournament.Next.Player1 >= 0) or (Tournament.Next.Player2 >= 0) then
      raise Exception.Create('Large rosters cannot enter the bracket');
    Tournament.Groups := TChallengeGroups.Create;
    if not Tournament.Groups.Configure(Count, ChallengeMinFormatSize(Count), 1) or
       (Length(Tournament.Groups.Standings) <> Count) then
      raise Exception.Create('The minimum supported heat size must accept the entire roster');
  finally
    Tournament.Free;
  end;
end;

procedure CheckTournament(Count, Winners: integer);
var
  Game: TPartyTournament;
  Live: set of byte;
  I, A, B, Loser, LastPhase: integer;
begin
  Game := TPartyTournament.Create;
  try
    Game.PlayersCount := Count;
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
      Game.Next.NamePlayer1 := IntToStr(A);
      Game.Next.NamePlayer2 := IntToStr(B);
      Game.RecordSong(9999, 0, false);
      Game.RecordSong(7000, 7000, true);
      if (Game.Wins(Game.Phase, A) <> 0) or (Game.Wins(Game.Phase, B) <> 0) then
        raise Exception.Create('Tie or unfinished song counted as a win');
      if (Winners and 1) = 0 then Loser := A else Loser := B;
      Winners := Winners shr 1;
      if Loser = A then Game.RecordSong(7000, 9000, true)
      else Game.RecordSong(9000, 7000, true);
      if Game.TournamentFinish or (Length(Game.EliminatedPlayers) <> I - 1) then
        raise Exception.Create('Best of three ended after one win');
      if Loser = A then Game.RecordSong(7999, 8000, true)
      else Game.RecordSong(8000, 7999, true);
      Exclude(Live, Loser);
      if I = Count - 1 then
      begin
        if Game.Phase <> 3 then raise Exception.Create('Missing final');
        if not Game.TournamentFinish or (Game.Winner <> IntToStr(A + B - Loser)) then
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

var Count, Winners, I, First: integer; Game: TPartyTournament;
begin
  for Count := 2 to ChallengeBracketMaxEntrants do
  begin
    if (ChallengePageRange(Count, 0, First) <> Count) or (First <> 0) or
       (ChallengeMinFormatSize(Count) <> 2) then
      raise Exception.Create('Bracket entrants must fit one page and retain the two-singer format');
    for Winners := 0 to (1 shl (Count - 1)) - 1 do CheckTournament(Count, Winners);
  end;
  CheckGroupEntry(17, 2);
  CheckGroupEntry(24, 9);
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
  WriteLn('PASS: every winner combination for 2..16 entrants, unfinished series and 17/24-entrant group setup');
end.
