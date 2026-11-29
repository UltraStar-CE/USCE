program PartyPhoneIdentityTest;

{$MODE Delphi}

uses UPartyPhoneIdentity;

procedure Check(const Expected, Assigned: UTF8String; Status: TPartyPhoneStatus);
begin
  if PartyPhoneStatus(Expected, Assigned) <> Status then Halt(1);
end;

begin
  Check('', 'phone-a', ppsLocal);
  Check('phone-a', 'phone-a', ppsMatched);
  Check('phone-a', '', ppsMissing);
  Check('phone-a', 'phone-b', ppsDifferent);
  Check('phone-a', 'PHONE-A', ppsDifferent);
  Check('phone-a', 'phone-a', ppsMatched);
  WriteLn('Party phone identity preflight passed');
end.
