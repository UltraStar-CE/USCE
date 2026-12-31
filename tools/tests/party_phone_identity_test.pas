program PartyPhoneIdentityTest;

{$MODE Delphi}

uses SysUtils, UPartyPhoneIdentity, URemoteMicSlots;

procedure Check(const Expected, Assigned: UTF8String; Status: TPartyPhoneStatus);
begin
  if PartyPhoneStatus(Expected, Assigned) <> Status then Halt(1);
end;

function Owner(const Id: UTF8String; Slot: integer; Connected: boolean = true): TPartyMicOwner;
begin
  Result.PlayerId := Id;
  Result.Slot := Slot;
  Result.Connected := Connected;
end;

procedure CheckHandoff;
var
  Desired, Previous, Room: TPartyMicOwners;
  Plan: TPartyMicAssignments;
  Reserved: TPartyMicReservations;
begin
  FillChar(Reserved, SizeOf(Reserved), 0);
  Reserved[1] := true;
  Reserved[2] := true;
  Reserved[3] := true;
  SetLength(Room, 2);
  Room[0] := Owner('phone-a', 1);
  Room[1] := Owner('phone-b', 2);
  Previous := Copy(Room);
  IncludePartyMicOwner(Previous, 'phone-b');
  IncludePartyMicOwner(Previous, 'retired');
  if (Length(Previous) <> 3) or (Previous[1].Slot <> 2) or not Previous[1].Connected or
     not HasPartyMicOwner(Previous, 'retired') or HasPartyMicOwner(Previous, 'PHONE-B') then Halt(40);
  Previous := nil;
  SetLength(Desired, 2);
  Desired[0] := Owner('phone-b', 1);
  Desired[1] := Owner('phone-a', 2);
  if not PlanPartyMicHandoff(Desired, nil, Room, Reserved, Plan) then Halt(2);
  if (Length(Plan) <> 2) or (Plan[0].PlayerId <> 'phone-b') or
     (Plan[0].FromSlot <> 2) or (Plan[0].Slot <> 1) or
     (Plan[1].PlayerId <> 'phone-a') or (Plan[1].FromSlot <> 1) or
     (Plan[1].Slot <> 2) then Halt(3);

  SetLength(Desired, 1);
  if PlanPartyMicHandoff(Desired, nil, Room, Reserved, Plan) or (Length(Plan) <> 0) then Halt(4);
  SetLength(Previous, 1);
  Previous[0] := Owner('phone-a', 1);
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan) then Halt(5);
  if (Length(Plan) <> 2) or (Plan[1].PlayerId <> 'phone-a') or
     (Plan[1].FromSlot <> 1) or (Plan[1].Slot <> 4) then Halt(6);

  Room[1].Connected := false;
  if PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan) or (Length(Plan) <> 0) then Halt(7);
  Room[1].Connected := true;
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan) then Halt(8);
  Room[0] := Owner('different-phone', 1);
  if PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan) or (Length(Plan) <> 0) then Halt(9);

  Room[0] := Owner('phone-b', 1);
  Room[1] := Owner('phone-a', 0);
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan) or (Length(Plan) <> 0) then Halt(10);
  if not PlanPartyMicHandoff(nil, Desired, Room, Reserved, Plan) or
     (Length(Plan) <> 1) or (Plan[0].PlayerId <> 'phone-b') or (Plan[0].Slot <> 4) then Halt(11);
  FillChar(Reserved, SizeOf(Reserved), 1);
  if not PlanPartyMicHandoff(nil, Desired, Room, Reserved, Plan) or
     (Length(Plan) <> 1) or (Plan[0].Slot <> 0) then Halt(12);
end;

procedure CheckRotation;
var
  I: integer;
  Desired, Previous, Room: TPartyMicOwners;
  Plan: TPartyMicAssignments;
  Reserved: TPartyMicReservations;
begin
  FillChar(Reserved, SizeOf(Reserved), 0);
  Reserved[1] := true;
  SetLength(Desired, 1);
  SetLength(Previous, 1);
  SetLength(Room, 2);
  Previous[0] := Owner('old', 1);
  Desired[0] := Owner('new', 1);
  Room[0] := Previous[0];
  Room[1] := Owner('new', 2);
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan, 2) or
     (Length(Plan) <> 2) or (Plan[1].Slot <> 2) then Halt(19);
  Room[0].Connected := false;
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan, 2) or
     (Length(Plan) <> 2) or (Plan[1].Slot <> 0) then Halt(20);
  if PlanPartyMicHandoff(Desired, nil, Room, Reserved, Plan, 2) then Halt(21);

  FillChar(Reserved, SizeOf(Reserved), 1);
  SetLength(Desired, MaxPhoneMicSlots);
  SetLength(Previous, MaxPhoneMicSlots);
  SetLength(Room, 2 * MaxPhoneMicSlots);
  for I := 0 to High(Desired) do
  begin
    Previous[I] := Owner('old' + IntToStr(I), I + 1);
    Desired[I] := Owner('new' + IntToStr(I), I + 1);
    Room[I] := Previous[I];
    Room[I + MaxPhoneMicSlots] := Owner(Desired[I].PlayerId, 0);
  end;
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan, MaxPhoneMicSlots) or
     (Length(Plan) <> MaxPhoneMicSlots) then Halt(22);
  for I := 0 to High(Plan) do
  begin
    if (Plan[I].PlayerId <> Room[I].PlayerId) or (Plan[I].Slot <> 0) then Halt(23);
    Room[I].Slot := 0;
  end;
  if not PlanPartyMicHandoff(Desired, Previous, Room, Reserved, Plan, MaxPhoneMicSlots) or
     (Length(Plan) <> MaxPhoneMicSlots) then Halt(24);
  for I := 0 to High(Plan) do
    if (Plan[I].PlayerId <> Desired[I].PlayerId) or (Plan[I].Slot <> I + 1) then Halt(25);
end;

procedure CheckWideHandoff;
var
  I: integer;
  Desired, Room: TPartyMicOwners;
  Plan: TPartyMicAssignments;
  Reserved: TPartyMicReservations;
begin
  FillChar(Reserved, SizeOf(Reserved), 0);
  for I := 1 to LegacyPhoneMicSlots do Reserved[I] := true;
  SetLength(Desired, 2);
  Desired[0] := Owner('phone-a', 13);
  Desired[1] := Owner('phone-b', MaxPhoneMicSlots);
  SetLength(Room, 2);
  Room[0] := Owner('phone-a', 0);
  Room[1] := Owner('phone-b', 0);
  if PlanPartyMicHandoff(Desired, nil, Room, Reserved, Plan) or (Length(Plan) <> 0) then Halt(13);
  if not PlanPartyMicHandoff(Desired, nil, Room, Reserved, Plan, MaxPhoneMicSlots) then Halt(14);
  if (Length(Plan) <> 2) or (Plan[0].Slot <> 13) or (Plan[1].Slot <> MaxPhoneMicSlots) then Halt(15);
  Desired[1].Slot := MaxPhoneMicSlots + 1;
  if PlanPartyMicHandoff(Desired, nil, Room, Reserved, Plan, MaxPhoneMicSlots) then Halt(16);
  SetLength(Desired, 1);
  Desired[0] := Owner('phone-a', 1);
  Room[0].Slot := 1;
  if not PlanPartyMicHandoff(nil, Desired, Room, Reserved, Plan, MaxPhoneMicSlots) or
     (Length(Plan) <> 1) or (Plan[0].Slot <> 13) then Halt(17);
  if not PlanPartyMicHandoff(nil, Desired, Room, Reserved, Plan) or
     (Length(Plan) <> 1) or (Plan[0].Slot <> 0) then Halt(18);
end;

begin
  Check('', 'phone-a', ppsLocal);
  Check('phone-a', 'phone-a', ppsMatched);
  Check('phone-a', '', ppsMissing);
  Check('phone-a', 'phone-b', ppsDifferent);
  Check('phone-a', 'PHONE-A', ppsDifferent);
  Check('phone-a', 'phone-a', ppsMatched);
  CheckHandoff;
  CheckWideHandoff;
  CheckRotation;
  WriteLn('Party phone identity preflight passed');
end.
