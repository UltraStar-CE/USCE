// UltraStar Community Edition - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

unit UDisplayRoles;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

type
  TDisplayRole = (drUnused, drPlayer1, drPlayer2, drPlayer3, drPlayer4, drLyrics, drVideo);
  TDisplayRoles = array of TDisplayRole;

const
  MaxPlayerDisplays = Ord(drPlayer4);

function DisplayForRole(const Roles: TDisplayRoles; Role: TDisplayRole): integer;
function ReadDisplayRoles(const Setting: string; Count: integer): TDisplayRoles;
function WriteDisplayRoles(const Roles: TDisplayRoles): string;
function NextPlayerRole(const Roles: TDisplayRoles): TDisplayRole;
procedure AssignDisplayRole(var Roles: TDisplayRoles; DisplayIndex: integer; Role: TDisplayRole);

implementation

function DisplayForRole(const Roles: TDisplayRoles; Role: TDisplayRole): integer;
var
  I: integer;
begin
  for I := 0 to High(Roles) do
    if Roles[I] = Role then Exit(I);
  Result := -1;
end;

procedure NormalizeRoles(var Roles: TDisplayRoles);
var
  Role: TDisplayRole;
  I, Found, Next: integer;
begin
  for Role := drPlayer1 to drVideo do
  begin
    Found := DisplayForRole(Roles, Role);
    if Found >= 0 then
      for I := Found + 1 to High(Roles) do
        if Roles[I] = Role then Roles[I] := drUnused;
  end;

  Next := Ord(drPlayer1);
  for Role := drPlayer1 to drPlayer4 do
  begin
    Found := DisplayForRole(Roles, Role);
    if Found < 0 then Continue;
    Roles[Found] := TDisplayRole(Next);
    Inc(Next);
  end;
  if (Next = Ord(drPlayer1)) and (Length(Roles) > 0) then Roles[0] := drPlayer1;
end;

function ReadDisplayRoles(const Setting: string; Count: integer): TDisplayRoles;
var
  I, Value: integer;
begin
  Result := nil;
  if Count <= 0 then Exit;
  SetLength(Result, Count);
  for I := 0 to High(Result) do
  begin
    if I >= Length(Setting) then Break;
    Value := Ord(Setting[I + 1]) - Ord('0');
    if (Value >= Ord(Low(TDisplayRole))) and (Value <= Ord(High(TDisplayRole))) then
      Result[I] := TDisplayRole(Value);
  end;
  NormalizeRoles(Result);
end;

function WriteDisplayRoles(const Roles: TDisplayRoles): string;
var
  I: integer;
begin
  SetLength(Result, Length(Roles));
  for I := 0 to High(Roles) do Result[I + 1] := Chr(Ord('0') + Ord(Roles[I]));
end;

function NextPlayerRole(const Roles: TDisplayRoles): TDisplayRole;
begin
  for Result := drPlayer2 to drPlayer4 do
    if DisplayForRole(Roles, Result) < 0 then Exit;
  Result := drPlayer4;
end;

procedure AssignDisplayRole(var Roles: TDisplayRoles; DisplayIndex: integer; Role: TDisplayRole);
var
  Other: integer;
begin
  if (DisplayIndex < 0) or (DisplayIndex > High(Roles)) then Exit;
  if Roles[DisplayIndex] = Role then Exit;
  if (Roles[DisplayIndex] = drPlayer1) and (Role in [drUnused, drLyrics, drVideo]) and
     (DisplayForRole(Roles, drPlayer2) < 0) then Exit;
  if Role <> drUnused then
  begin
    Other := DisplayForRole(Roles, Role);
    if Other >= 0 then Roles[Other] := Roles[DisplayIndex];
  end;
  Roles[DisplayIndex] := Role;
  NormalizeRoles(Roles);
end;

end.
