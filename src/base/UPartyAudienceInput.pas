unit UPartyAudienceInput;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses fpjson;

type
  TAudienceCounts = array of integer;
  TReactionKind = (rkHeart, rkThumb, rkClap);
  TCheerBursts = array of array[TReactionKind] of QWord;

procedure CaptureCheerBursts(Bursts: TJSONArray; TargetCount: integer; Tick: QWord;
  var Times: TCheerBursts);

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

procedure CaptureCheerBursts(Bursts: TJSONArray; TargetCount: integer; Tick: QWord;
  var Times: TCheerBursts);
var
  I, Team: integer;
  Kind: TReactionKind;
  Burst: TJSONObject;
  Symbol: string;
begin
  for I := 0 to Bursts.Count - 1 do
  begin
    if not (Bursts.Items[I] is TJSONObject) then Continue;
    Burst := Bursts.Objects[I];
    Team := AudienceNumber(Burst.Find('target'), -1);
    if (Team < 0) or (Team >= TargetCount) then Continue;
    Symbol := Burst.Get('reaction', '');
    if Symbol = 'heart' then Kind := rkHeart else if Symbol = 'thumb' then Kind := rkThumb
    else if Symbol = 'clap' then Kind := rkClap else Continue;
    if AudienceNumber(Burst.Find('count'), 0) <= 0 then Continue;
    // Refresh a single pulse per singer and symbol. Scoring uses Counts separately.
    if Length(Times) <> TargetCount then SetLength(Times, TargetCount);
    Times[Team][Kind] := Tick;
  end;
end;

end.
