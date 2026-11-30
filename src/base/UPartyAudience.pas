unit UPartyAudience;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses fpjson;

type
  TPartyAudienceKind = (pakNone, pakVote, pakTap, pakReaction, pakChallenge);
  TAudienceLabels = array of UTF8String;

function AudienceRoundKind: TPartyAudienceKind;
function OpenAudience(Kind: TPartyAudienceKind; const Targets, Performing: TAudienceLabels;
  DurationMs: integer): boolean;
procedure CloseAudience;
procedure ReceiveAudience(Message: TJSONObject);
function AudienceOpen: boolean;
function AudienceCount(Index: integer): integer;
function AudienceSummary: UTF8String;
function ReactionSummary: UTF8String;

var
  ShowReactionScore: boolean = false;

implementation

uses SysUtils, ULanguage, UParty, URemoteBridgeIPC;

const
  KindName: array[TPartyAudienceKind] of UTF8String =
    ('', 'vote', 'tap', 'reaction', 'challenge');

var
  CurrentKind: TPartyAudienceKind;
  CurrentId: UTF8String;
  Serial: QWord;
  ExpiresAt: QWord;
  Labels: TAudienceLabels;
  Counts: array of integer;
  BurstText: UTF8String;
  BurstExpiresAt: QWord;

function AudienceRoundKind: TPartyAudienceKind;
var
  Mode: integer;
  Name: UTF8String;
begin
  Result := pakNone;
  if not Party.bPartyGame or (Party.CurrentRound < 0) or
     (Party.CurrentRound >= Length(Party.Rounds)) then Exit;
  Mode := Party.Rounds[Party.CurrentRound].Mode;
  if (Mode < 0) or (Mode >= Length(Party.Modes)) then Exit;
  Name := Party.Modes[Mode].Name;
  if Name = 'AudienceChoice' then Result := pakVote
  else if Name = 'RapidTap' then Result := pakTap
  else if Name = 'SpectatorChallenge' then Result := pakChallenge;
end;

function OpenAudience(Kind: TPartyAudienceKind; const Targets, Performing: TAudienceLabels;
  DurationMs: integer): boolean;
var
  Packet: TJSONObject;
  TargetList, Excluded: TJSONArray;
  LabelText: UTF8String;
  Now: QWord;
begin
  CloseAudience;
  Result := RemoteBridgeIPC.PartyAudienceSupported and (Length(Targets) > 0);
  if not Result then Exit;
  Now := GetTickCount64;
  Inc(Serial);
  CurrentId := IntToStr(Now) + '-' + IntToStr(Serial);
  CurrentKind := Kind;
  Labels := Copy(Targets);
  SetLength(Counts, Length(Labels));
  // Wait briefly for the relay's final tally after its authoritative deadline.
  ExpiresAt := Now + QWord(DurationMs) + 500;
  Packet := TJSONObject.Create(['type', 'party.audience.state', 'phase', 'open',
    'kind', KindName[Kind], 'id', CurrentId, 'durationMs', DurationMs]);
  try
    TargetList := TJSONArray.Create;
    Packet.Add('targets', TargetList);
    for LabelText in Targets do TargetList.Add(LabelText);
    Excluded := TJSONArray.Create;
    Packet.Add('performing', Excluded);
    for LabelText in Performing do if LabelText <> '' then Excluded.Add(LabelText);
    RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
  finally
    Packet.Free;
  end;
end;

procedure CloseAudience;
var
  Packet: TJSONObject;
begin
  if CurrentId <> '' then
  begin
    Packet := TJSONObject.Create(['type', 'party.audience.state', 'phase', 'close', 'id', CurrentId]);
    try
      RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
    finally
      Packet.Free;
    end;
  end;
  CurrentId := '';
  CurrentKind := pakNone;
  Labels := nil;
  Counts := nil;
  BurstText := '';
  ExpiresAt := 0;
end;

procedure ReceiveAudience(Message: TJSONObject);
var
  Values: TJSONArray;
  Burst: TJSONObject;
  I, N: integer;
  function Group(const Key, Caption: UTF8String): UTF8String;
  var Count: integer;
  begin
    Result := '';
    Count := Burst.Get(Key, 0);
    if Count > 0 then Result := '  ' + Caption + ' x' + IntToStr(Count);
  end;
begin
  if (CurrentId = '') or (Message.Get('id', '') <> CurrentId) or
     (Message.Get('kind', '') <> KindName[CurrentKind]) then Exit;
  Values := Message.Arrays['counts'];
  if (Values = nil) or (Values.Count <> Length(Counts)) then Exit;
  for I := 0 to High(Counts) do
  begin
    N := Values.Integers[I];
    if N >= Counts[I] then Counts[I] := N;
  end;
  if Message.Get('closed', false) then ExpiresAt := 0;
  if CurrentKind = pakReaction then
  begin
    Burst := Message.Objects['burst'];
    if (Burst = nil) or (Burst.Count = 0) then Exit;
    BurstText := Group('heart', Language.Translate('PARTY_REACTION_HEART')) +
      Group('thumb', Language.Translate('PARTY_REACTION_THUMB')) +
      Group('clap', Language.Translate('PARTY_REACTION_CLAP'));
    BurstExpiresAt := GetTickCount64 + 1500;
  end;
end;

function AudienceOpen: boolean;
begin
  Result := (CurrentId <> '') and RemoteBridgeIPC.PartyAudienceSupported and
    (GetTickCount64 < ExpiresAt);
end;

function AudienceCount(Index: integer): integer;
begin
  Result := 0;
  if (Index >= 0) and (Index < Length(Counts)) then Result := Counts[Index];
end;

function AudienceSummary: UTF8String;
var
  I, Maximum: integer;
  Winners, Title: UTF8String;
  Tied: boolean;
begin
  Result := '';
  if CurrentKind = pakVote then Title := Language.Translate('MODE_AUDIENCECHOICE_NAME')
  else if CurrentKind = pakTap then Title := Language.Translate('MODE_RAPIDTAP_NAME')
  else Exit;
  if AudienceOpen then
  begin
    if CurrentKind = pakVote then Exit(Language.Translate('PARTY_AUDIENCE_VOTE_OPEN'));
    Exit(Language.Translate('PARTY_AUDIENCE_TAP_OPEN'));
  end;
  Maximum := 0;
  Winners := '';
  Tied := false;
  for I := 0 to High(Counts) do
    if Counts[I] > Maximum then
    begin
      Maximum := Counts[I];
      Winners := Labels[I];
      Tied := false;
    end
    else if (Maximum > 0) and (Counts[I] = Maximum) then
    begin
      Winners := Winners + ', ' + Labels[I];
      Tied := true;
    end;
  if Maximum = 0 then
  begin
    if CurrentKind = pakVote then Exit(Language.Translate('PARTY_AUDIENCE_NO_VOTES'));
    Exit(Language.Translate('PARTY_AUDIENCE_NO_TAPS'));
  end;
  if Tied then Winners := Format(Language.Translate('PARTY_AUDIENCE_TIE'), [Winners]);
  Result := Format(Language.Translate('PARTY_AUDIENCE_RESULT'), [Title, Winners, Maximum]);
end;

function ReactionSummary: UTF8String;
var
  I: integer;
begin
  Result := '';
  if CurrentKind <> pakReaction then Exit;
  for I := 0 to High(Counts) do
  begin
    if Result <> '' then Result := Result + '  ';
    Result := Result + Labels[I] + ' ' + IntToStr(Counts[I]);
  end;
  if GetTickCount64 < BurstExpiresAt then Result := Result + BurstText;
  if Result <> '' then Result := Format(Language.Translate('PARTY_REACTION_TOTAL'), [Result]);
end;

end.
