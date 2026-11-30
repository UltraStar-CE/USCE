unit UPartyAudience;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses fpjson, UPartyCheer;

type
  TPartyAudienceKind = (pakNone, pakVote, pakTap, pakReaction, pakChallenge, pakCheer);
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
  RoundCheer: TPartyCheerScore;
type
  TCheerBurst = record
    Team, Kind: integer;
    Tick: QWord;
  end;
var
  CheerBursts: array[0..47] of TCheerBurst;
function CheerPoints(Team: integer): integer;
function HasRoundCheers: boolean;
procedure AdvanceCheering(Position: double; Playing: boolean);

implementation

uses SysUtils, ULanguage, UParty, URemoteBridgeIPC;

const
  KindName: array[TPartyAudienceKind] of UTF8String =
    ('', 'vote', 'tap', 'reaction', 'challenge', 'cheer');

var
  CurrentKind: TPartyAudienceKind;
  CurrentId: UTF8String;
  Serial: QWord;
  ExpiresAt: QWord;
  ReceivedFinal: boolean;
  Labels: TAudienceLabels;
  Counts: array of integer;
  BurstText: UTF8String;
  BurstExpiresAt, CheerSnapshotTick: QWord;
  CheerEligible, NextBurst: integer;
  RoundReceivedPoints: boolean;

function CheerPoints(Team: integer): integer;
begin
  Result := RoundCheer.Points(Team);
end;

function HasRoundCheers: boolean;
begin
  Result := RoundReceivedPoints;
end;

procedure AdvanceCheering(Position: double; Playing: boolean);
var I: integer;
begin
  if CurrentKind <> pakCheer then Exit;
  if AudienceOpen and (GetTickCount64 - CheerSnapshotTick <= 4500) then
    RoundCheer.Advance(Position, Playing, Counts, CheerEligible)
  else
    RoundCheer.Advance(Position, Playing, [], 0);
  if not RoundReceivedPoints then
    for I := 0 to High(Counts) do
      if CheerPoints(I) > 0 then
      begin
        RoundReceivedPoints := true;
        Break;
      end;
end;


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
  else if Name = 'RapidTap' then Result := pakCheer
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
  if Kind = pakCheer then
  begin
    RoundReceivedPoints := false;
    CheerSnapshotTick := 0;
    CheerEligible := 0;
    Result := Result and RemoteBridgeIPC.PartyCheerSupported;
  end;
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
  ReceivedFinal := false;
  Labels := nil;
  Counts := nil;
  BurstText := '';
  FillChar(CheerBursts, SizeOf(CheerBursts), 0);
  ExpiresAt := 0;
end;

procedure CaptureCheerBursts(Bursts: TJSONArray);
var
  I, N, Team, Kind, J: integer;
  Burst: TJSONObject;
  Symbol: string;
begin
  for I := 0 to Bursts.Count - 1 do
  begin
    if not (Bursts.Items[I] is TJSONObject) then Continue;
    Burst := Bursts.Objects[I];
    Team := Burst.Get('target', -1);
    if (Team < 0) or (Team >= Length(Counts)) then Continue;
    Symbol := Burst.Get('reaction', '');
    if Symbol = 'heart' then Kind := 0 else if Symbol = 'thumb' then Kind := 1
    else if Symbol = 'clap' then Kind := 2 else Continue;
    N := Burst.Get('count', 0);
    if N > 3 then N := 3;
    for J := 1 to N do
    begin
      CheerBursts[NextBurst].Team := Team;
      CheerBursts[NextBurst].Kind := Kind;
      CheerBursts[NextBurst].Tick := GetTickCount64;
      NextBurst := (NextBurst + 1) mod Length(CheerBursts);
    end;
  end;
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
  if (CurrentKind in [pakReaction, pakCheer]) and (Message.Find('bursts') is TJSONArray) then
    CaptureCheerBursts(Message.Arrays['bursts']);
  if CurrentKind = pakCheer then
  begin
    CheerSnapshotTick := GetTickCount64;
    CheerEligible := Message.Get('eligibleCount', 0);
    for I := 0 to High(Counts) do Counts[I] := Values.Integers[I];
    if Message.Get('closed', false) then CheerEligible := 0;
    Exit;
  end;
  for I := 0 to High(Counts) do
  begin
    N := Values.Integers[I];
    if N >= Counts[I] then Counts[I] := N;
  end;
  if Message.Get('closed', false) then
  begin
    ReceivedFinal := true;
    ExpiresAt := 0;
  end;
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
  if not ReceivedFinal then Exit(Language.Translate('PARTY_AUDIENCE_UNAVAILABLE'));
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
