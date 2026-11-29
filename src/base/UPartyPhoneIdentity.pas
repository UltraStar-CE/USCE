unit UPartyPhoneIdentity;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

type
  TPartyPhoneStatus = (ppsLocal, ppsMissing, ppsDifferent, ppsMatched);

function PartyPhoneStatus(const ExpectedId, AssignedId: UTF8String): TPartyPhoneStatus;

implementation

function PartyPhoneStatus(const ExpectedId, AssignedId: UTF8String): TPartyPhoneStatus;
begin
  if ExpectedId = '' then Exit(ppsLocal);
  if AssignedId = '' then Exit(ppsMissing);
  if ExpectedId <> AssignedId then Exit(ppsDifferent);
  Result := ppsMatched;
end;

end.
