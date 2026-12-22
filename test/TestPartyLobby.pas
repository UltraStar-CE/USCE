program TestPartyLobby;

{$mode delphi}{$H+}

uses SysUtils, UPartyLobby;

var
  Lobby: TPartyLobby;
  Roster: TPartyLobbyRoster;
  Edits: TPartyLobbyNameEdits;
  Before: integer;

procedure Check(Condition: boolean; const MessageText: string);
begin
  if not Condition then raise Exception.Create(MessageText);
end;

procedure SetSeat(Index, Team, Singer: integer; const Name, TeamName: UTF8String);
begin
  Roster[Index].Team := Team;
  Roster[Index].Singer := Singer;
  Roster[Index].Name := Name;
  Roster[Index].TeamName := TeamName;
end;

procedure Apply;
var
  Edit: TPartyLobbyNameEdit;
  I: integer;
begin
  for Edit in Edits do
    for I := 0 to High(Roster) do
      if (Roster[I].Team = Edit.Team) and (Roster[I].Singer = Edit.Singer) then
        Roster[I].Name := Edit.Name;
end;

procedure ClaimIs(Team, Singer: integer; const ExpectedOwner: UTF8String; ExpectedMic: boolean);
var
  Owner: UTF8String;
  Mic: boolean;
begin
  Lobby.GetClaim(Team, Singer, Owner, Mic);
  Check((Owner = ExpectedOwner) and (Mic = ExpectedMic), 'Wrong seat owner or microphone intent');
end;

procedure CheckExpandedRoster;
const
  MaxTeams = 24;
  MaxMembers = 24;
var
  Team, Member: integer;
begin
  SetLength(Roster, MaxTeams * MaxMembers);
  for Team := 0 to MaxTeams - 1 do
    for Member := 0 to MaxMembers - 1 do
      SetSeat(Team * MaxMembers + Member, Team, Member, 'Local', 'Team ' + IntToStr(Team + 1));
  Check(Lobby.Update(Roster, true, true, 'MAX', 1), 'Publish every team and member across setup pages');
  Check(Lobby.Claim(Lobby.Revision, '24/24', 'phone-last', 'Last singer', true, Edits) = '',
    'The last offscreen member can claim a seat');
  Check((Length(Edits) = 1) and (Edits[0].Team = 23) and (Edits[0].Singer = 23),
    'A claim refers to the full roster, not the visible page');
  Apply;
  Check(Lobby.Update(Roster, true, true, 'MAX', 1), 'Publish the offscreen edit');
  ClaimIs(23, 23, 'phone-last', true);
  Check(Lobby.Claim(Lobby.Revision, '1/1', 'phone-last', 'Moved singer', false, Edits) = '',
    'Move a claim across opposite pages');
  Apply;
  Check((Roster[0].Name = 'Moved singer') and (Roster[High(Roster)].Name = 'Local'),
    'A cross-page move restores the prior local name');
  Check(Lobby.Update(Roster, true, true, 'MAX', 1), 'Publish the cross-page edit');
  ClaimIs(0, 0, 'phone-last', false);
  ClaimIs(23, 23, '', false);
end;

procedure CheckShuffle;
var
  Attempt, Claimed: integer;
  Owner: UTF8String;
  Mic: boolean;
begin
  SetLength(Roster, 2);
  SetSeat(0, 0, 0, 'First local', 'Blue');
  SetSeat(1, 1, 0, 'Second local', 'Gold');
  Check(Lobby.Update(Roster, true, true, 'SHUFFLE', 1), 'Publish shuffle roster');
  Check(Lobby.Claim(Lobby.Revision, '1/1', 'phone', 'Singer', true, Edits) = '',
    'Claim a mic before shuffling');
  Apply;
  Check(Lobby.Update(Roster, true, true, 'SHUFFLE', 1), 'Publish mic before shuffling');
  Before := Lobby.Revision;

  RandSeed := 17;
  for Attempt := 1 to 50 do
  begin
    Lobby.ShuffleMembers(Roster);
    if Roster[1].Name = 'Singer' then Break;
  end;
  Check(Roster[1].Name = 'Singer', 'Move the claimed singer to the other team');
  Check((Roster[0].Name = 'Second local') and (Roster[0].TeamName = 'Blue') and
    (Roster[1].TeamName = 'Gold'), 'Keep team identities fixed while moving singers');
  Check(Lobby.Update(Roster, true, true, 'SHUFFLE', 1), 'Publish the shuffled roster');
  Check(Lobby.Revision = Before + 1, 'Shift the roster revision with the shuffled claims');
  ClaimIs(0, 0, '', false);
  ClaimIs(1, 0, 'phone', true);
  Check(Lobby.Claim(Lobby.Revision, '1/1', 'phone', 'Singer', true, Edits) = '',
    'Shuffled phone can move again');
  Apply;
  Check(Roster[1].Name = 'First local', 'The previous name moved with the original claim');

  Roster[0].Name := 'Manual rename';
  Lobby.ShuffleMembers(Roster);
  Check(Lobby.Update(Roster, true, true, 'SHUFFLE', 1), 'Publish manually edited shuffle');
  for Claimed := 0 to High(Roster) do
  begin
    Lobby.GetClaim(Roster[Claimed].Team, Roster[Claimed].Singer, Owner, Mic);
    Check((Owner = '') and not Mic, 'Never restore a claim that the host edited away');
  end;
end;

begin
  Lobby := TPartyLobby.Create;
  try
    SetLength(Roster, 3);
    SetSeat(0, 0, 0, 'Alex', 'Blue');
    SetSeat(1, 0, 1, 'Morgan', 'Blue');
    SetSeat(2, 1, 0, 'Sam', 'Gold');

    Check(Lobby.Claim(0, '1/1', 'phone-a', 'Daniel', false, Edits) = 'lobby_closed',
      'A closed lobby must reject claims');
    Check(not Lobby.Update(Roster, true, false, '', 0), 'Disconnected roster must not publish');
    Check(Lobby.Claim(0, '1/1', 'phone-a', 'Daniel', false, Edits) = 'lobby_closed',
      'A disconnected lobby must reject claims');
    Check(Lobby.Update(Roster, true, true, 'ABC', 1), 'Initial roster must publish');
    Before := Lobby.Revision;
    Check(Before = 1, 'Initial revision must be one');
    Check(not Lobby.Update(Roster, true, true, 'ABC', 1), 'Unchanged roster must stay quiet');
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Room status change must republish');
    Check(Lobby.Revision = Before, 'Status-only publication must preserve revision');

    Check(Lobby.Claim(Before, '1/1', 'phone-a', '  Daniel  ', false, Edits) = '',
      'Valid controller-only claim must succeed');
    Check((Length(Edits) = 1) and (Edits[0].Name = 'Daniel'), 'Claim must trim and update the seat');
    Apply;
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'New claim must publish');
    ClaimIs(0, 0, 'phone-a', false);
    Check(Lobby.Revision = Before + 1, 'New owner must advance the revision');
    Check(Lobby.Claim(Before, '1/1', 'phone-a', 'Daniel', false, Edits) = 'stale_roster',
      'A replay with the previous revision must be rejected');
    Before := Lobby.Revision;

    Check(Lobby.Claim(Before, '1/1', 'phone-a', 'Daniel', false, Edits) = '', 'Same-owner replay must succeed');
    Check(Length(Edits) = 0, 'Repeat claim must preserve names');
    Check(not Lobby.Update(Roster, true, true, 'ABC', 2), 'Repeat claim must preserve the roster');
    Check(Lobby.Claim(Before, '1/1', 'phone-a', 'Daniel', true, Edits) = '', 'Phone intent may change');
    ClaimIs(0, 0, 'phone-a', true);
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'A mic-only change must publish');
    Check(Lobby.Revision = Before + 1, 'A mic-only change must advance the wire revision');
    Before := Lobby.Revision;
    Check(Lobby.Update(Roster, true, true, 'ABC', 2, true), 'A forced snapshot must send');
    Check(Lobby.Revision = Before, 'An unchanged snapshot must preserve the wire revision');

    Check(Lobby.Claim(Before, '1/1', 'phone-b', 'Maria', true, Edits) = 'seat_unavailable',
      'Contest must reject the other claimant');
    Check((Length(Edits) = 0) and (Lobby.Revision = Before), 'Rejected claim must have no side effects');
    Check(Lobby.Claim(Before, '1/2', '', 'Maria', true, Edits) = 'invalid_player', 'Empty owner must be rejected');
    Check(Lobby.Claim(Before, '1/2', 'phone-b', '   ', false, Edits) = 'invalid_player', 'Blank name must be rejected');
    Check(Lobby.Claim(Before, '01/2', 'phone-b', 'Maria', false, Edits) = 'seat_unavailable',
      'Seat IDs must match the published spelling');
    ClaimIs(0, 0, 'phone-a', true);

    Check(Lobby.Claim(Before, '2/1', 'phone-b', 'Maria', true, Edits) = '', 'Second owner must claim another seat');
    Apply;
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Second owner must publish');
    Before := Lobby.Revision;
    Check(Lobby.Claim(Before, '2/1', 'phone-a', 'Daniel', true, Edits) = 'seat_unavailable',
      'Moving to an occupied seat must fail atomically');
    ClaimIs(0, 0, 'phone-a', true);
    ClaimIs(1, 0, 'phone-b', true);

    Check(Lobby.Claim(Before, '1/2', 'phone-a', 'Daniel', false, Edits) = '', 'Owner must be able to move');
    Check(Length(Edits) = 2, 'A move must restore the source and rename the destination');
    Apply;
    Check((Roster[0].Name = 'Alex') and (Roster[1].Name = 'Daniel'), 'Move must restore previous local name');
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'A move must publish');
    ClaimIs(0, 0, '', false);
    ClaimIs(0, 1, 'phone-a', false);

    Roster[2].Name := 'Host rename';
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Host rename must publish and release claim');
    ClaimIs(1, 0, '', false);
    SetLength(Roster, 1);
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Roster reduction must publish');
    ClaimIs(0, 1, '', false);
    Check(Lobby.Claim(Lobby.Revision, '1/2', 'phone-a', 'Daniel', false, Edits) = 'seat_unavailable',
      'Removed seat must not accept a claim');
    SetLength(Roster, 2);
    SetSeat(1, 0, 1, 'Daniel', 'Blue');
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Re-added seat must publish');
    ClaimIs(0, 1, '', false);

    Check(Lobby.Claim(Lobby.Revision, '1/1', 'phone-a', 'Daniel', true, Edits) = '', 'Seat can be claimed again');
    Apply;
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Reclaim must publish');
    Check(Lobby.Update(nil, false, true, 'ABC', 2), 'Closing should publish an empty snapshot');
    Check(Lobby.Claim(Lobby.Revision, '1/1', 'phone-a', 'Daniel', true, Edits) = 'lobby_closed',
      'Hidden lobby must stop accepting claims');
    Check(Lobby.Update(Roster, true, true, 'ABC', 2), 'Reopening should publish seats');
    ClaimIs(0, 0, 'phone-a', true);
    Check(Lobby.Update(Roster, true, true, 'XYZ', 3), 'Room change must publish');
    ClaimIs(0, 0, '', false);
    Check(Lobby.Claim(Lobby.Revision, '1/1', 'phone-b', 'Robin', true, Edits) = '', 'Bind before losing connection');
    Apply;
    Lobby.Update(Roster, true, true, 'XYZ', 3);
    Lobby.Update(Roster, true, false, '', 4);
    ClaimIs(0, 0, 'phone-b', true);
    Roster[0].Name := 'New singer';
    Check(not Lobby.Update(Roster, true, false, '', 4), 'An offline local edit must stay local');
    ClaimIs(0, 0, '', false);
    CheckExpandedRoster;
    CheckShuffle;
    Writeln('Party lobby tests passed.');
  finally
    Lobby.Free;
  end;
end.
