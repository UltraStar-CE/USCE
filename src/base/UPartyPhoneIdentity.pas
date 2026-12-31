unit UPartyPhoneIdentity;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses URemoteMicSlots;

type
  TPartyPhoneStatus = (ppsLocal, ppsMissing, ppsDifferent, ppsMatched);
  TPartyMicOwner = record
    PlayerId: UTF8String;
    Slot: integer;
    Connected: boolean;
  end;
  TPartyMicOwners = array of TPartyMicOwner;
  TPartyMicAssignment = record
    PlayerId: UTF8String;
    FromSlot, Slot: integer;
  end;
  TPartyMicAssignments = array of TPartyMicAssignment;
  TPartyMicReservations = array[1..MaxPhoneMicSlots] of boolean;

function HasPartyMicOwner(const Owners: TPartyMicOwners; const Id: UTF8String): boolean;
procedure IncludePartyMicOwner(var Owners: TPartyMicOwners; const Id: UTF8String);
function PartyPhoneStatus(const ExpectedId, AssignedId: UTF8String): TPartyPhoneStatus;
function PlanPartyMicHandoff(const Desired, Previous, Room: TPartyMicOwners;
  const Reserved: TPartyMicReservations; out Assignments: TPartyMicAssignments;
  SlotLimit: integer = LegacyPhoneMicSlots): boolean;

implementation

function PartyPhoneStatus(const ExpectedId, AssignedId: UTF8String): TPartyPhoneStatus;
begin
  if ExpectedId = '' then Exit(ppsLocal);
  if AssignedId = '' then Exit(ppsMissing);
  if ExpectedId <> AssignedId then Exit(ppsDifferent);
  Result := ppsMatched;
end;

function HasPartyMicOwner(const Owners: TPartyMicOwners; const Id: UTF8String): boolean;
var Owner: TPartyMicOwner;
begin
  for Owner in Owners do
    if Owner.PlayerId = Id then Exit(true);
  Result := false;
end;

procedure IncludePartyMicOwner(var Owners: TPartyMicOwners; const Id: UTF8String);
begin
  if HasPartyMicOwner(Owners, Id) then Exit;
  SetLength(Owners, Length(Owners) + 1);
  Owners[High(Owners)].PlayerId := Id;
end;

function PlanPartyMicHandoff(const Desired, Previous, Room: TPartyMicOwners;
  const Reserved: TPartyMicReservations; out Assignments: TPartyMicAssignments;
  SlotLimit: integer): boolean;
var
  Wanted, Prior, Occupant: TPartyMicOwner;
  Plan: TPartyMicAssignments;
  Busy: TPartyMicReservations;
  I, J, FromSlot: integer;
  procedure MoveOwner(const PlayerId: UTF8String; Source, Destination: integer);
  var Index: integer;
  begin
    Index := Length(Plan);
    SetLength(Plan, Index + 1);
    Plan[Index].PlayerId := PlayerId;
    Plan[Index].FromSlot := Source;
    Plan[Index].Slot := Destination;
  end;
begin
  Result := false;
  Assignments := nil;
  if (SlotLimit < 1) or (SlotLimit > High(Busy)) then Exit;
  Plan := nil;
  Busy := Reserved;
  for Occupant in Room do
    if (Occupant.Slot >= Low(Busy)) and (Occupant.Slot <= SlotLimit) and
       not HasPartyMicOwner(Desired, Occupant.PlayerId) then
      Busy[Occupant.Slot] := true;
  for J := 0 to High(Desired) do
  begin
    Wanted := Desired[J];
    if (Wanted.PlayerId = '') or (Wanted.Slot < 1) or (Wanted.Slot > SlotLimit) then Exit;
    Busy[Wanted.Slot] := true;
    for I := 0 to J - 1 do
      if (Desired[I].PlayerId = Wanted.PlayerId) or (Desired[I].Slot = Wanted.Slot) then Exit;
    FromSlot := -1;
    for Occupant in Room do
      if Occupant.Connected and (Occupant.PlayerId = Wanted.PlayerId) then
        FromSlot := Occupant.Slot;
    if (FromSlot < 0) or (FromSlot > SlotLimit) then Exit;
    if FromSlot <> Wanted.Slot then MoveOwner(Wanted.PlayerId, FromSlot, Wanted.Slot);
  end;
  for Prior in Previous do
    if (Prior.Slot >= Low(Reserved)) and (Prior.Slot <= SlotLimit) and
       Reserved[Prior.Slot] and not HasPartyMicOwner(Desired, Prior.PlayerId) then
      for Occupant in Room do
        if (Occupant.PlayerId = Prior.PlayerId) and (Occupant.Slot = Prior.Slot) then
        begin
          if not Occupant.Connected then
          begin
            // Only release a disconnected phone when another singer needs its slot.
            for Wanted in Desired do
              if Wanted.Slot = Prior.Slot then MoveOwner(Prior.PlayerId, Prior.Slot, 0);
            Continue;
          end;
          I := Low(Busy);
          while (I <= SlotLimit) and Busy[I] do Inc(I);
          if I <= SlotLimit then
          begin
            MoveOwner(Prior.PlayerId, Prior.Slot, I);
            Busy[I] := true;
          end
          else
            MoveOwner(Prior.PlayerId, Prior.Slot, 0);
        end;
  for Wanted in Desired do
    for Occupant in Room do
      if (Occupant.Slot = Wanted.Slot) and (Occupant.PlayerId <> Wanted.PlayerId) then
      begin
        I := 0;
        while (I < Length(Plan)) and (Plan[I].PlayerId <> Occupant.PlayerId) do Inc(I);
        if I = Length(Plan) then Exit;
      end;
  if Length(Plan) > MaxPhoneMicSlots then
  begin
    // The relay accepts at most 24 moves. Move all current owners atomically
    // (including cycles), then replan the unslotted arrivals after the ack.
    J := 0;
    for I := 0 to High(Plan) do
      if Plan[I].FromSlot > 0 then
      begin
        Plan[J] := Plan[I];
        Inc(J);
      end;
    SetLength(Plan, J);
  end;
  Assignments := Plan;
  Result := true;
end;

end.
