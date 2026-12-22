unit UPartyLobby;

{$mode delphi}{$H+}

interface

type
  TPartyLobbySeat = record
    Team, Singer: integer;
    Name, TeamName: UTF8String;
  end;
  TPartyLobbyRoster = array of TPartyLobbySeat;

  TPartyLobbyNameEdit = record
    Team, Singer: integer;
    Name: UTF8String;
  end;
  TPartyLobbyNameEdits = array of TPartyLobbyNameEdit;

  TPartyLobby = class
  private type
    TClaimedSeat = record
      Seat: TPartyLobbySeat;
      Owner, PreviousName: UTF8String;
      PhoneMic: boolean;
    end;
    TClaimedSeats = array of TClaimedSeat;
  private
    FSeats, FPublished: TClaimedSeats;
    FOpen, FConnected, FHasPublished: boolean;
    FRoom: UTF8String;
    FRevision, FStatusSequence: integer;
    function FindSeat(Team, Singer: integer): integer;
    function MatchesPublished(const Seats: TClaimedSeats): boolean;
  public
    class function SeatId(Team, Singer: integer): UTF8String; static;
    function Update(const Roster: TPartyLobbyRoster; Open, Connected: boolean;
      const Room: UTF8String; StatusSequence: integer; Force: boolean = false): boolean;
    function Claim(Revision: integer; const Id, Owner, DisplayName: UTF8String;
      PhoneMic: boolean; out Edits: TPartyLobbyNameEdits): string;
    procedure GetClaim(Team, Singer: integer; out Owner: UTF8String; out PhoneMic: boolean);
    procedure ShuffleMembers(var Roster: TPartyLobbyRoster);
    property Revision: integer read FRevision;
  end;

implementation

uses SysUtils;

class function TPartyLobby.SeatId(Team, Singer: integer): UTF8String;
begin
  Result := IntToStr(Team + 1) + '/' + IntToStr(Singer + 1);
end;

function TPartyLobby.FindSeat(Team, Singer: integer): integer;
begin
  for Result := 0 to High(FSeats) do
    if (FSeats[Result].Seat.Team = Team) and (FSeats[Result].Seat.Singer = Singer) then
      Exit;
  Result := -1;
end;

function TPartyLobby.MatchesPublished(const Seats: TClaimedSeats): boolean;
var
  I: integer;
begin
  if not FHasPublished or (Length(Seats) <> Length(FPublished)) then Exit(false);
  for I := 0 to High(Seats) do
    if (Seats[I].Seat.Team <> FPublished[I].Seat.Team) or
       (Seats[I].Seat.Singer <> FPublished[I].Seat.Singer) or
       (Seats[I].Seat.Name <> FPublished[I].Seat.Name) or
       (Seats[I].Seat.TeamName <> FPublished[I].Seat.TeamName) or
       (Seats[I].PhoneMic <> FPublished[I].PhoneMic) or
       (Seats[I].Owner <> FPublished[I].Owner) then
      Exit(false);
  Result := true;
end;

function TPartyLobby.Update(const Roster: TPartyLobbyRoster; Open, Connected: boolean;
  const Room: UTF8String; StatusSequence: integer; Force: boolean): boolean;
var
  Current, Visible: TClaimedSeats;
  I, Old: integer;
begin
  Result := false;
  FOpen := Open;
  FConnected := Connected;
  if Connected and (Room <> FRoom) then
  begin
    FSeats := nil;
    FHasPublished := false;
    FRoom := Room;
  end;

  Visible := nil;
  if Open then
  begin
    SetLength(Current, Length(Roster));
    for I := 0 to High(Roster) do
    begin
      Old := FindSeat(Roster[I].Team, Roster[I].Singer);
      if (Old >= 0) and (FSeats[Old].Seat.Name = Roster[I].Name) then
        Current[I] := FSeats[Old];
      Current[I].Seat := Roster[I];
    end;
    FSeats := Current;
    Visible := FSeats;
  end;

  if not Connected then
  begin
    FHasPublished := false;
    Exit;
  end;
  if not MatchesPublished(Visible) then
  begin
    Inc(FRevision);
    FPublished := Copy(Visible);
    FHasPublished := true;
    Force := true;
  end;
  Result := Force or (StatusSequence <> FStatusSequence);
  FStatusSequence := StatusSequence;
end;

function TPartyLobby.Claim(Revision: integer; const Id, Owner, DisplayName: UTF8String;
  PhoneMic: boolean; out Edits: TPartyLobbyNameEdits): string;
var
  I, Target: integer;
  Name: UTF8String;

  procedure Rename(Index: integer; const NewName: UTF8String);
  var
    Edit: integer;
  begin
    Edit := Length(Edits);
    SetLength(Edits, Edit + 1);
    Edits[Edit].Team := FSeats[Index].Seat.Team;
    Edits[Edit].Singer := FSeats[Index].Seat.Singer;
    Edits[Edit].Name := NewName;
    FSeats[Index].Seat.Name := NewName;
  end;

begin
  Edits := nil;
  if not (FOpen and FConnected and FHasPublished) then Exit('lobby_closed');
  if Revision <> FRevision then Exit('stale_roster');
  Name := Trim(DisplayName);
  if (Owner = '') or (Name = '') then Exit('invalid_player');

  Target := -1;
  for I := 0 to High(FSeats) do
    if Id = SeatId(FSeats[I].Seat.Team, FSeats[I].Seat.Singer) then
    begin
      Target := I;
      Break;
    end;
  if Target < 0 then Exit('seat_unavailable');
  if (FSeats[Target].Owner <> '') and (FSeats[Target].Owner <> Owner) then Exit('seat_unavailable');

  for I := 0 to High(FSeats) do
    if (I <> Target) and (FSeats[I].Owner = Owner) then
    begin
      Rename(I, FSeats[I].PreviousName);
      FSeats[I].Owner := '';
      FSeats[I].PreviousName := '';
      FSeats[I].PhoneMic := false;
    end;
  if FSeats[Target].Owner = '' then
    FSeats[Target].PreviousName := FSeats[Target].Seat.Name;
  FSeats[Target].Owner := Owner;
  FSeats[Target].PhoneMic := PhoneMic;
  if FSeats[Target].Seat.Name <> Name then Rename(Target, Name);
  Result := '';
end;

procedure TPartyLobby.GetClaim(Team, Singer: integer; out Owner: UTF8String;
  out PhoneMic: boolean);
var
  I: integer;
begin
  Owner := '';
  PhoneMic := false;
  I := FindSeat(Team, Singer);
  if I < 0 then Exit;
  Owner := FSeats[I].Owner;
  PhoneMic := (Owner <> '') and FSeats[I].PhoneMic;
end;

procedure TPartyLobby.ShuffleMembers(var Roster: TPartyLobbyRoster);
var
  Members: TClaimedSeats;
  Member: TClaimedSeat;
  I, J: integer;
begin
  SetLength(Members, Length(Roster));
  for I := 0 to High(Roster) do
  begin
    if FOpen then
    begin
      J := FindSeat(Roster[I].Team, Roster[I].Singer);
      if (J >= 0) and (FSeats[J].Seat.Name = Roster[I].Name) then
        Members[I] := FSeats[J];
    end;
    Members[I].Seat := Roster[I];
  end;

  // Shuffle the singer and claim together, then restore each seat's team and position.
  for I := High(Members) downto 1 do
  begin
    J := Random(I + 1);
    Member := Members[J];
    Members[J] := Members[I];
    Members[I] := Member;
  end;
  for I := 0 to High(Roster) do
  begin
    Roster[I].Name := Members[I].Seat.Name;
    Members[I].Seat := Roster[I];
  end;
  if FOpen then FSeats := Members;
end;

end.
