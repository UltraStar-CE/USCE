unit UPartyPhoneIdentity;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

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
  TPartyMicReservations = array[1..12] of boolean;

function PartyPhoneStatus(const ExpectedId, AssignedId: UTF8String): TPartyPhoneStatus;
function PlanPartyMicHandoff(const Desired, Previous, Room: TPartyMicOwners;
  const Reserved: TPartyMicReservations; out Assignments: TPartyMicAssignments): boolean;

implementation

function PartyPhoneStatus(const ExpectedId, AssignedId: UTF8String): TPartyPhoneStatus;
begin
  if ExpectedId = '' then Exit(ppsLocal);
  if AssignedId = '' then Exit(ppsMissing);
  if ExpectedId <> AssignedId then Exit(ppsDifferent);
  Result := ppsMatched;
end;

function PlanPartyMicHandoff(const Desired, Previous, Room: TPartyMicOwners;
  const Reserved: TPartyMicReservations; out Assignments: TPartyMicAssignments): boolean;
var
  Wanted, Prior, Occupant: TPartyMicOwner;
  Plan: TPartyMicAssignments;
  Busy: TPartyMicReservations;
  I, J, FromSlot: integer;
  function IsDesired(const PlayerId: UTF8String): boolean;
  var Owner: TPartyMicOwner;
  begin
    for Owner in Desired do
      if Owner.PlayerId = PlayerId then Exit(true);
    Result := false;
  end;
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
  Plan := nil;
  Busy := Reserved;
  for Occupant in Room do
    if (Occupant.Slot >= Low(Busy)) and (Occupant.Slot <= High(Busy)) then
      Busy[Occupant.Slot] := true;
  for J := 0 to High(Desired) do
  begin
    Wanted := Desired[J];
    if (Wanted.PlayerId = '') or (Wanted.Slot < 1) or (Wanted.Slot > 12) then Exit;
    Busy[Wanted.Slot] := true;
    for I := 0 to J - 1 do
      if (Desired[I].PlayerId = Wanted.PlayerId) or (Desired[I].Slot = Wanted.Slot) then Exit;
    FromSlot := -1;
    for Occupant in Room do
      if Occupant.Connected and (Occupant.PlayerId = Wanted.PlayerId) then
        FromSlot := Occupant.Slot;
    if FromSlot < 0 then Exit;
    if FromSlot <> Wanted.Slot then MoveOwner(Wanted.PlayerId, FromSlot, Wanted.Slot);
  end;
  for Prior in Previous do
    if (Prior.Slot >= Low(Reserved)) and (Prior.Slot <= High(Reserved)) and
       Reserved[Prior.Slot] and not IsDesired(Prior.PlayerId) then
      for Occupant in Room do
        if Occupant.Connected and (Occupant.PlayerId = Prior.PlayerId) and
           (Occupant.Slot = Prior.Slot) then
        begin
          I := Low(Busy);
          while (I <= High(Busy)) and Busy[I] do Inc(I);
          if I <= High(Busy) then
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
  Assignments := Plan;
  Result := true;
end;

end.
