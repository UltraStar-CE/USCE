program TestDisplayRoles;
{$MODE Delphi}

uses
  UDisplayRoles;

var
  Roles: TDisplayRoles;

procedure Check(Condition: boolean; const Scenario: string);
begin
  if Condition then Exit;
  WriteLn(Scenario);
  Halt(1);
end;

begin
  Roles := ReadDisplayRoles('', 6);
  Check(WriteDisplayRoles(Roles) = '100000', 'Default to the first display');
  Check(NextPlayerRole(Roles) = drPlayer2, 'Offer only the next player role');
  AssignDisplayRole(Roles, 1, drPlayer2);
  Check(NextPlayerRole(Roles) = drPlayer3, 'Offer the third role after assigning two');
  AssignDisplayRole(Roles, 2, drPlayer3);
  AssignDisplayRole(Roles, 3, drPlayer4);
  AssignDisplayRole(Roles, 4, drLyrics);
  AssignDisplayRole(Roles, 5, drVideo);
  Check(WriteDisplayRoles(Roles) = '123456', 'Keep all six distinct roles');
  AssignDisplayRole(Roles, 3, drPlayer1);
  Check(WriteDisplayRoles(Roles) = '123156', 'Allow the same player view on two displays');
  AssignDisplayRole(Roles, 0, drPlayer4);
  Check(WriteDisplayRoles(Roles) = '423156', 'Move the other role to swap the displays');
  AssignDisplayRole(Roles, 1, drUnused);
  Check(WriteDisplayRoles(Roles) = '302156', 'Compact the remaining player sequence');
  Roles := ReadDisplayRoles('000001', 1);
  Check(WriteDisplayRoles(Roles) = '1', 'Fall back when the configured display is unavailable');
  AssignDisplayRole(Roles, 0, drVideo);
  Check(WriteDisplayRoles(Roles) = '1', 'Retain one player display');
  Roles := ReadDisplayRoles('33456', 5);
  Check(WriteDisplayRoles(Roles) = '11256', 'Compact missing roles while preserving mirrors');
  AssignDisplayRole(Roles, 4, drLyrics);
  Check(WriteDisplayRoles(Roles) = '11255', 'Allow mirrored lyrics');
  Roles := ReadDisplayRoles('1166', 4);
  Check(CountDisplayRole(Roles, drVideo) = 2, 'Allow mirrored video');
  AssignDisplayRole(Roles, 0, drPlayer2);
  Check(WriteDisplayRoles(Roles) = '2166', 'Split a mirrored role into separate player screens');
  WriteLn('Display role tests passed');
end.
