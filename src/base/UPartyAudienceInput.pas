unit UPartyAudienceInput;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses fpjson;

type
  TAudienceCounts = array of integer;

function AudienceNumber(Value: TJSONData; Fallback: integer): integer;
function ReadAudienceCounts(Message: TJSONObject; Expected: integer;
  out Counts: TAudienceCounts): boolean;

implementation

uses SysUtils;

function AudienceNumber(Value: TJSONData; Fallback: integer): integer;
var
  N: Int64;
begin
  // Avoid fpjson's narrowing conversions on oversized or fractional numbers.
  if (Value = nil) or (Value.JSONType <> jtNumber) or
     (TJSONNumber(Value).NumberType = ntFloat) or
     not TryStrToInt64(Value.AsString, N) or (N < 0) or (N > High(integer)) then
    Exit(Fallback);
  Result := N;
end;

function ReadAudienceCounts(Message: TJSONObject; Expected: integer;
  out Counts: TAudienceCounts): boolean;
var
  Values: TJSONData;
  I: integer;
begin
  Result := false;
  Values := Message.Find('counts');
  if not (Values is TJSONArray) or (Values.Count <> Expected) then Exit;
  SetLength(Counts, Expected);
  for I := 0 to Expected - 1 do
  begin
    Counts[I] := AudienceNumber(Values.Items[I], -1);
    if Counts[I] < 0 then Exit;
  end;
  Result := true;
end;

end.
