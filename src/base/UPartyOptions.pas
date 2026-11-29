unit UPartyOptions;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

type
  TPartyOptionValues = array of integer;
  TPartyRoundOptionValues = array of TPartyOptionValues;
  TPartyOptionLabels = array of UTF8String;
  TPartyModeOption = record
    Key, LabelText, MaximumKey: UTF8String;
    Values: TPartyOptionValues;
    ValueLabels: TPartyOptionLabels;
    DefaultValue: integer;
  end;
  TPartyModeOptions = array of TPartyModeOption;

function PartyOptionIndex(const Option: TPartyModeOption; Value: integer): integer;
function PartyOptionsValid(const Options: TPartyModeOptions): boolean;
function ResolvePartyOptions(const Options: TPartyModeOptions;
  const Settings: TPartyOptionValues): TPartyOptionValues;
function SetPartyOptionValue(const Options: TPartyModeOptions; var Settings: TPartyOptionValues;
  Index, Value: integer): boolean;

implementation

function PartyOptionIndex(const Option: TPartyModeOption; Value: integer): integer;
var
  I: integer;
begin
  for I := 0 to High(Option.Values) do
    if Option.Values[I] = Value then Exit(I);
  Result := -1;
end;

function MaximumIndex(const Options: TPartyModeOptions; Index: integer): integer;
var
  I: integer;
begin
  if Options[Index].MaximumKey <> '' then
    for I := 0 to High(Options) do
      if Options[I].Key = Options[Index].MaximumKey then Exit(I);
  Result := -1;
end;

function PartyOptionsValid(const Options: TPartyModeOptions): boolean;
var
  I, Upper: integer;
  Paired: array of boolean;
begin
  Result := false;
  SetLength(Paired, Length(Options));
  for I := 0 to High(Options) do
  begin
    if PartyOptionIndex(Options[I], Options[I].DefaultValue) < 0 then Exit;
    if Options[I].MaximumKey = '' then Continue;
    Upper := MaximumIndex(Options, I);
    if (Upper < 0) or (Upper = I) then Exit;
    if Paired[I] or Paired[Upper] or
       (Options[I].DefaultValue > Options[Upper].DefaultValue) then Exit;
    Paired[I] := true;
    Paired[Upper] := true;
  end;
  Result := true;
end;

function ResolvePartyOptions(const Options: TPartyModeOptions;
  const Settings: TPartyOptionValues): TPartyOptionValues;
var
  I, Upper: integer;
begin
  Result := nil;
  SetLength(Result, Length(Options));
  for I := 0 to High(Options) do
  begin
    Result[I] := Options[I].DefaultValue;
    if (I < Length(Settings)) and (PartyOptionIndex(Options[I], Settings[I]) >= 0) then
      Result[I] := Settings[I];
  end;
  for I := 0 to High(Options) do
  begin
    Upper := MaximumIndex(Options, I);
    if (Upper >= 0) and (Result[I] > Result[Upper]) then
    begin
      Result[I] := Options[I].DefaultValue;
      Result[Upper] := Options[Upper].DefaultValue;
    end;
  end;
end;

function SetPartyOptionValue(const Options: TPartyModeOptions; var Settings: TPartyOptionValues;
  Index, Value: integer): boolean;
var
  I, Upper, Other, Choice, Nearest: integer;
  LowerChanged, Found: boolean;
begin
  Result := false;
  if (Index < 0) or (Index > High(Options)) or (Length(Settings) <> Length(Options)) then Exit;
  if PartyOptionIndex(Options[Index], Value) < 0 then Exit;
  for I := 0 to High(Options) do
  begin
    Upper := MaximumIndex(Options, I);
    if Upper < 0 then Continue;
    if (I = Index) and (Value > Settings[Upper]) then
      Other := Upper
    else if (Upper = Index) and (Value < Settings[I]) then
      Other := I
    else
      Continue;

    LowerChanged := I = Index;
    Found := false;
    Nearest := Value;
    for Choice in Options[Other].Values do
      if (LowerChanged and (Choice >= Value) and (not Found or (Choice < Nearest))) or
         (not LowerChanged and (Choice <= Value) and (not Found or (Choice > Nearest))) then
      begin
        Found := true;
        Nearest := Choice;
      end;
    if not Found then Exit;
    Settings[Other] := Nearest;
    Break;
  end;
  Settings[Index] := Value;
  Result := true;
end;

end.
