{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UParty.pas $
 * $Id: UParty.pas 2581 2010-07-18 10:33:05Z whiteshark0 $
 *}

unit UPartyTournament;

interface

{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF}

uses UChallengeGroups;

const
  BracketSeedOrder: array[0..15] of byte = (0, 8, 4, 12, 3, 11, 7, 15, 1, 9, 5, 13, 2, 10, 6, 14);
  ChallengeBracketMaxEntrants = Length(BracketSeedOrder);
  ChallengePageFields = ChallengeBracketMaxEntrants - 1;

function ChallengePageRange(EntrantCount, Page: integer; out First: integer): integer;
function ChallengeMinFormatSize(EntrantCount: integer): integer;

type

  NextPlayers = record
    Player1: integer;
    Player2: integer;
    NamePlayer1: UTF8String;
    NamePlayer2: UTF8String;
  end;

  TPartyTournament = class
  private
    SeriesWins: array[0..3, 0..15] of integer;
  public
    Groups: TChallengeGroups;
    PlayingHeat: TChallengeHeat;
    PlayersCount: integer;
    Rounds: array[0..3] of integer;
    Winner: UTF8String;

    LastPlayer: integer;
    Phase:      integer;
    EliminatedPlayers: array of integer;
    Next: NextPlayers;
    TournamentFinish: boolean;

    function Wins(Stage, Slot: integer): integer;
    procedure RecordSong(Score1, Score2: integer; SungToEnd: boolean);

    procedure SelectNextPair;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;

  end;

var
  PartyTournament: TPartyTournament;

implementation

function ChallengePageRange(EntrantCount, Page: integer; out First: integer): integer;
begin
  First := 0;
  if EntrantCount <= ChallengeBracketMaxEntrants then Exit(EntrantCount);
  if Page = 0 then Exit(ChallengePageFields);
  First := ChallengePageFields;
  Result := EntrantCount - First;
end;

function ChallengeMinFormatSize(EntrantCount: integer): integer;
begin
  if EntrantCount > ChallengeBracketMaxEntrants then Exit(ChallengeMinHeatSize);
  Result := 2;
end;

//-------------
// Just the constructor
//-------------
constructor TPartyTournament.Create;
begin
  inherited;

  Clear;
end;

destructor TPartyTournament.Destroy;
begin
  Groups.Free;
  inherited;
end;

procedure TPartyTournament.SelectNextPair;
var
  Active: set of byte;
  I, Slot, GroupSize: integer;

  function FindPair(AfterSlot: integer): boolean;
  var
    First, Left, Right, Pos: integer;
  begin
    First := 0;
    while First < Length(BracketSeedOrder) do
    begin
      if First > AfterSlot then
      begin
        Left := -1;
        Right := -1;
        for Pos := First to First + GroupSize - 1 do
          if Pos in Active then
            if Pos < First + GroupSize div 2 then Left := Pos else Right := Pos;
        if (Left >= 0) and (Right >= 0) then
        begin
          Next.Player1 := Left;
          Next.Player2 := Right;
          Exit(true);
        end;
      end;
      Inc(First, GroupSize);
    end;
    Result := false;
  end;

begin
  if TournamentFinish then Exit;
  Next.Player1 := -1;
  Next.Player2 := -1;
  if (PlayersCount < 2) or (PlayersCount > ChallengeBracketMaxEntrants) then Exit;
  Active := [];
  for I := 0 to PlayersCount - 1 do Include(Active, BracketSeedOrder[I]);
  for Slot in EliminatedPlayers do Exclude(Active, Slot);
  while Phase <= High(Rounds) do
  begin
    GroupSize := 2 shl Phase;
    if FindPair(LastPlayer) then Exit;
    // A best-of series can need another pass through this phase.
    if LastPlayer >= 0 then
    begin
      LastPlayer := -1;
      if FindPair(LastPlayer) then Exit;
    end;
    if Phase = High(Rounds) then Break;
    Inc(Phase);
  end;
  Next.Player1 := -1;
  Next.Player2 := -1;
end;

function TPartyTournament.Wins(Stage, Slot: integer): integer;
begin
  Result := SeriesWins[Stage, Slot];
end;

procedure TPartyTournament.RecordSong(Score1, Score2: integer; SungToEnd: boolean);
var
  A, B, WinSlot, LoseSlot: integer;
begin
  A := Next.Player1;
  B := Next.Player2;
  if TournamentFinish or (A < 0) or (B < 0) then Exit;
  LastPlayer := B;
  if SeriesWins[Phase, A] < 0 then SeriesWins[Phase, A] := 0;
  if SeriesWins[Phase, B] < 0 then SeriesWins[Phase, B] := 0;
  if not SungToEnd or (Score1 = Score2) then Exit;

  if Score1 > Score2 then
  begin
    WinSlot := A;
    LoseSlot := B;
  end
  else
  begin
    WinSlot := B;
    LoseSlot := A;
  end;
  Inc(SeriesWins[Phase, WinSlot]);
  if SeriesWins[Phase, WinSlot] <= Rounds[Phase] div 2 then Exit;
  if Phase = High(Rounds) then
  begin
    TournamentFinish := true;
    if WinSlot = A then Winner := Next.NamePlayer1 else Winner := Next.NamePlayer2;
  end
  else
  begin
    SetLength(EliminatedPlayers, Length(EliminatedPlayers) + 1);
    EliminatedPlayers[High(EliminatedPlayers)] := LoseSlot;
  end;
end;

{ clears all party specific data previously stored }
procedure TPartyTournament.Clear;
var
  I, J: Integer;
begin

  Groups.Free;
  Groups := nil;
  PlayingHeat := Default(TChallengeHeat);
  Next.Player1 := -1;
  Next.Player2 := -1;

  LastPlayer := -1;
  SetLength(EliminatedPlayers, 0);
  Phase := 0;
  TournamentFinish := false;
  Winner := '';

  for I := 0 to 3 do
  begin
    for J := 0 to 15 do
    begin
      SeriesWins[I, J] := -1;
    end;
  end;
end;

end.
