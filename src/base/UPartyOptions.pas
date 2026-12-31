unit UPartyOptions;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

const
  MaxPartyJokers = 5;

type
  TPartyOptionValues = array of integer;
  TPartyRoundOptionValues = array of TPartyOptionValues;
  TPartyOptionLabels = array of UTF8String;
  TPartyModeOption = record
    Key, LabelText, MaximumKey, ActivityKey: UTF8String;
    Values: TPartyOptionValues;
    ValueLabels: TPartyOptionLabels;
    DefaultValue: integer;
    CoverageFor: UTF8String; // paired with the preceding probability in the editor
    RandomValue: integer; // nonzero for individual challenges in the Random pool
  end;
  TPartyModeOptions = array of TPartyModeOption;

procedure AddPartyActivity(var Pool: TPartyModeOptions; const Id, Caption: UTF8String;
  DefaultEnabled: integer; const Params: TPartyModeOptions);
function PartyActivitySettings(const Pool: TPartyModeOptions; const Settings: TPartyOptionValues;
  const Id: UTF8String; const Params: TPartyModeOptions): TPartyOptionValues;

function PartyOptionKeyIndex(const Options: TPartyModeOptions; const Key: UTF8String): integer;
function PartyOptionValue(const Options: TPartyModeOptions; const Values: TPartyOptionValues;
  const Key: UTF8String; DefaultValue: integer = 0): integer;
function PartyOptionIndex(const Option: TPartyModeOption; Value: integer): integer;
function PartyOptionsValid(const Options: TPartyModeOptions): boolean;
function ResolvePartyOptions(const Options: TPartyModeOptions;
  const Settings: TPartyOptionValues): TPartyOptionValues;
function SetPartyOptionValue(const Options: TPartyModeOptions; var Settings: TPartyOptionValues;
  Index, Value: integer): boolean;

procedure DrawCompatibleSingingOptions(const Schema: TPartyModeOptions; var Values: TPartyOptionValues;
  MaxVoices: integer; CanPassMic: boolean; TeamCount: integer = 2; SoloSinger: boolean = false);

// A range, an effect and its coverage, or an activity and its parameters
// must stay together when the host exposes settings to a Party lobby.
function PartyOptionGroup(const Options: TPartyModeOptions; Index: integer): UTF8String;

implementation

function PartyOptionGroup(const Options: TPartyModeOptions; Index: integer): UTF8String;
var I: integer;
begin
  if Options[Index].ActivityKey <> '' then Exit(Options[Index].ActivityKey);
  if Options[Index].CoverageFor <> '' then Exit(Options[Index].CoverageFor);
  Result := Options[Index].Key;
  for I := 0 to High(Options) do
    if Options[I].MaximumKey = Result then Exit(Options[I].Key);
end;

function PartyOptionIndex(const Option: TPartyModeOption; Value: integer): integer;
var
  I: integer;
begin
  for I := 0 to High(Option.Values) do
    if Option.Values[I] = Value then Exit(I);
  Result := -1;
end;

function PartyOptionKeyIndex(const Options: TPartyModeOptions; const Key: UTF8String): integer;
var I: integer;
begin
  for I := 0 to High(Options) do
    if Options[I].Key = Key then Exit(I);
  Result := -1;
end;

function PartyOptionValue(const Options: TPartyModeOptions; const Values: TPartyOptionValues;
  const Key: UTF8String; DefaultValue: integer): integer;
var I: integer;
begin
  I := PartyOptionKeyIndex(Options, Key);
  if (I < 0) or (I > High(Values)) then Exit(DefaultValue);
  Result := Values[I];
end;

// Keep the activity switch and its namespaced parameters in registration order.
procedure AddPartyActivity(var Pool: TPartyModeOptions; const Id, Caption: UTF8String;
  DefaultEnabled: integer; const Params: TPartyModeOptions);
var Start, I: integer;
begin
  if PartyOptionKeyIndex(Pool, Id) >= 0 then Exit;
  Start := Length(Pool);
  SetLength(Pool, Start + 1 + Length(Params));
  Pool[Start].Key := Id;
  Pool[Start].LabelText := Caption;
  Pool[Start].Values := TPartyOptionValues.Create(0, 1);
  Pool[Start].ValueLabels := TPartyOptionLabels.Create('OPTION_VALUE_OFF', 'PARTY_RULE_AVAILABLE');
  Pool[Start].DefaultValue := DefaultEnabled;
  for I := 0 to High(Params) do
  begin
    Pool[Start + 1 + I] := Params[I];
    with Pool[Start + 1 + I] do
    begin
      ActivityKey := Id;
      Key := Id + '_' + Key;
      if MaximumKey <> '' then MaximumKey := Id + '_' + MaximumKey;
    end;
  end;
end;

function PartyActivitySettings(const Pool: TPartyModeOptions; const Settings: TPartyOptionValues;
  const Id: UTF8String; const Params: TPartyModeOptions): TPartyOptionValues;
var I, J: integer;
begin
  Result := ResolvePartyOptions(Params, nil);
  for I := 0 to High(Params) do
  begin
    J := PartyOptionKeyIndex(Pool, Id + '_' + Params[I].Key);
    if (J >= 0) and (J <= High(Settings)) and (Pool[J].ActivityKey = Id) then
      Result[I] := Settings[J];
  end;
end;

function MaximumIndex(const Options: TPartyModeOptions; Index: integer): integer;
begin
  if Options[Index].MaximumKey = '' then Exit(-1);
  Result := PartyOptionKeyIndex(Options, Options[Index].MaximumKey);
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

// The host enables a pool for the evening. Keep independent rules together,
// and draw between rules that require different singers or different endings.
procedure DrawCompatibleSingingOptions(const Schema: TPartyModeOptions; var Values: TPartyOptionValues;
  MaxVoices: integer; CanPassMic: boolean; TeamCount: integer; SoloSinger: boolean);
  function Value(const Key: UTF8String): integer;
  begin
    Result := PartyOptionValue(Schema, Values, Key);
  end;
  procedure ClearRule(const Key: UTF8String; DefaultValue: integer = 0);
  var I: integer;
  begin
    I := PartyOptionKeyIndex(Schema, Key);
    if (I >= 0) and (I <= High(Values)) then Values[I] := DefaultValue;
  end;
var
  Handoff, Multipart, Survival, SharedLines: boolean;
begin
  if Value('team_voices') > MaxVoices then ClearRule('team_voices', 1);
  if TeamCount = 1 then
  begin
    ClearRule('handicap');
    ClearRule('blind_lead');
  end;
  if SoloSinger then
  begin
    ClearRule('shared_lines');
    ClearRule('choir');
  end;
  // Scored choir cues are sampled before playback can confirm a pitch shift.
  if Value('choir') = 2 then ClearRule('key_change');
  if not CanPassMic then
  begin
    ClearRule('pass_mic');
    ClearRule('pass_medley');
  end;
  Multipart := Value('team_voices') > 1;
  Survival := (Value('hold_the_line') <> 0) or (Value('perfect_lines') <> 0);
  Handoff := (Value('pass_medley') <> 0) or (Value('pass_mic') <> 0);
  SharedLines := Value('shared_lines') <> 0;
  if Handoff and (Multipart or Survival or SharedLines or
     (Value('handicap') <> 0) or (Value('short_song') <> 0) or (Value('choir') = 2)) then
  begin
    if Random(2) = 0 then
    begin
      ClearRule('team_voices', 1);
      ClearRule('shared_lines');
      ClearRule('hold_the_line');
      ClearRule('perfect_lines');
      ClearRule('handicap');
      ClearRule('short_song');
      if Value('choir') = 2 then ClearRule('choir');
      Exit;
    end;
    ClearRule('pass_medley');
    ClearRule('pass_mic');
  end;
  if SharedLines and (Multipart or Survival or (Value('handicap') <> 0)) then
  begin
    if Random(2) = 0 then
    begin
      ClearRule('team_voices', 1);
      ClearRule('hold_the_line');
      ClearRule('perfect_lines');
      ClearRule('handicap');
      Exit;
    end;
    ClearRule('shared_lines');
  end;
  if Survival and Multipart then
    if Random(2) = 0 then ClearRule('team_voices', 1)
    else
    begin
      ClearRule('hold_the_line');
      ClearRule('perfect_lines');
    end;
end;

end.
