unit UPartyAudience;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses fpjson, UParty, UPartyCheer;

type
  TPartyAudienceKind = (pakNone, pakVote, pakTap, pakReaction, pakChallenge, pakCheer);
  TAudienceLabels = array of UTF8String;

  TSongAudience = record
  private
    FWindowId: UTF8String;
    FReactionRoomSeq: integer;
    FNextReactionCheck: QWord;
    FAudienceLine, FAudiencePending: integer;
    FAudienceStart, FAudienceEnd: real;
    FAudienceUsed, FAudienceHide, FReactionCaption: boolean;
    function OpenWindow(Kind: TPartyAudienceKind; const Targets, Performing: TAudienceLabels;
      DurationMs: integer): boolean;
    procedure CloseWindow;
    procedure RefreshReactions;
  public
    procedure Start(StartTime: real);
    procedure Reset;
    procedure Seek(Position: real);
    procedure Pause;
    procedure Update(Playing, PlaybackSeeked: boolean);
    procedure Finish(Playing: boolean);
    function Caption: UTF8String;
    property HidesLyrics: boolean read FAudienceHide;
  end;

procedure RegisterStockAudience(Game: TPartyGame);
procedure SendSongAudienceCue(RemoteSongSeq: integer; const Phase, Caption: UTF8String; OnlyTeam: integer);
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

uses SysUtils, Math, Generics.Collections, ULanguage, UMusic, UNote, USong, URemoteBridgeIPC, UPartyAudienceInput;

procedure RegisterStockAudience(Game: TPartyGame);

  procedure Add(const Name, SessionOption: string);
  var
    Mode: TParty_ModeInfo;
  begin
    Game.DefaultModeInfo(Mode);
    Mode.Name := Name;
    Mode.SessionOption := SessionOption;
    Mode.CanParty := true;
    if SessionOption = 'audience_choice' then Mode.TeamCount := Mode.TeamCount and not 1;
    Game.RegisterMode(Mode);
  end;

begin
  Add('AudienceChoice', 'audience_choice');
  Add('RapidTap', 'rapid_tap');
  Add('SpectatorChallenge', 'spectator_challenge');
end;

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
  Counts: TAudienceCounts;
  VoteRoomSeq: integer;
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

function RoomSequence: integer;
var
  Connected: boolean;
  DisplayCode: UTF8String;
  Players: integer;
begin
  RemoteBridgeIPC.GetRoomStatus(Connected, DisplayCode, Result, Players);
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
  if Kind = pakVote then VoteRoomSeq := RoomSequence;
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
    Team := AudienceNumber(Burst.Find('target'), -1);
    if (Team < 0) or (Team >= Length(Counts)) then Continue;
    Symbol := Burst.Get('reaction', '');
    if Symbol = 'heart' then Kind := 0 else if Symbol = 'thumb' then Kind := 1
    else if Symbol = 'clap' then Kind := 2 else Continue;
    N := AudienceNumber(Burst.Find('count'), 0);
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
  Values: TAudienceCounts;
  Burst: TJSONObject;
  I, N: integer;
  function Group(const Key, Caption: UTF8String): UTF8String;
  var Count: integer;
  begin
    Result := '';
    Count := AudienceNumber(Burst.Find(Key), 0);
    if Count > 0 then Result := '  ' + Caption + ' x' + IntToStr(Count);
  end;
begin
  if (CurrentId = '') or (Message.Get('id', '') <> CurrentId) or
     (Message.Get('kind', '') <> KindName[CurrentKind]) then Exit;
  if not ReadAudienceCounts(Message, Length(Counts), Values) then Exit;
  if (CurrentKind in [pakReaction, pakCheer]) and (Message.Find('bursts') is TJSONArray) then
    CaptureCheerBursts(Message.Arrays['bursts']);
  if CurrentKind = pakCheer then
  begin
    CheerSnapshotTick := GetTickCount64;
    CheerEligible := AudienceNumber(Message.Find('eligibleCount'), 0);
    Counts := Values;
    if Message.Get('closed', false) then CheerEligible := 0;
    Exit;
  end;
  for I := 0 to High(Counts) do
  begin
    N := Values[I];
    if N >= Counts[I] then Counts[I] := N;
  end;
  if Message.Get('closed', false) then
  begin
    ReceivedFinal := true;
    ExpiresAt := 0;
  end;
  if CurrentKind = pakReaction then
  begin
    if not (Message.Find('burst') is TJSONObject) then Exit;
    Burst := Message.Objects['burst'];
    if Burst.Count = 0 then Exit;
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
  // The relay closes a pending vote on disconnect, even if the room resumes.
  if Result and (CurrentKind = pakVote) then Result := RoomSequence = VoteRoomSeq;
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
    if Counts[I] = 0 then Continue;
    if Result <> '' then Result := Result + '  ';
    Result := Result + Labels[I] + ' ' + IntToStr(Counts[I]);
  end;
  if GetTickCount64 < BurstExpiresAt then Result := Result + BurstText;
  if Result <> '' then Result := Format(Language.Translate('PARTY_REACTION_TOTAL'), [Result]);
end;

function TSongAudience.OpenWindow(Kind: TPartyAudienceKind; const Targets,
  Performing: TAudienceLabels; DurationMs: integer): boolean;
begin
  Result := OpenAudience(Kind, Targets, Performing, DurationMs);
  FWindowId := CurrentId;
end;

procedure TSongAudience.CloseWindow;
begin
  if (FWindowId <> '') and (CurrentId = FWindowId) then CloseAudience;
  FWindowId := '';
end;

function SingingNoteSpans: TPartyCheerSpans;
var
  Notes: TList<TPartyCheerSpan>;
  Seen: array of boolean;
  I, Track: integer;
  Line: TLine;
  Note: TLineFragment;
  Span: TPartyCheerSpan;
begin
  if (CurrentSong = nil) or (CurrentSong.BPM < MIN_BPM) then Exit(nil);
  SetLength(Seen, Length(CurrentSong.Tracks));
  Notes := TList<TPartyCheerSpan>.Create;
  try
    for I := 0 to PlayersPlay - 1 do
    begin
      Track := Player[I].Track;
      if (Track < 0) or (Track > High(Seen)) or Seen[Track] then Continue;
      Seen[Track] := true;
      for Line in CurrentSong.Tracks[Track].Lines do
        for Note in Line.Notes do
        begin
          if Note.ScoreExcluded or (Note.NoteType = ntFreestyle) or (Note.Duration <= 0) then Continue;
          Span.First := GetTimeFromBeat(Note.StartBeat);
          Span.Last := GetTimeFromBeat(Note.EndBeat);
          Notes.Add(Span);
        end;
    end;
    Result := Notes.ToArray;
  finally
    Notes.Free;
  end;
end;

procedure TSongAudience.Start(StartTime: real);
var
  Targets: TAudienceLabels;
  I: integer;
begin
  if AudienceRoundKind = pakCheer then
  begin
    RoundCheer.Start(SingingNoteSpans, StartTime, LyricsState.TotalTime, Length(Party.RoundTeams));
    SetLength(Targets, Length(Party.RoundTeams));
    for I := 0 to High(Targets) do Targets[I] := Party.RoundTeams[I].Name;
    OpenWindow(pakCheer, Targets, nil, 86400000);
    Exit;
  end;
  if (AudienceRoundKind = pakChallenge) or (PlayersPlay = 0) then Exit;
  if Party.bPartyGame and not Party.ReactionsEnabled then Exit;
  FReactionCaption := true;
  RefreshReactions;
end;

procedure TSongAudience.RefreshReactions;
var
  Targets, Performing: TAudienceLabels;
  I: integer;
begin
  FNextReactionCheck := GetTickCount64 + 1000;
  if (FWindowId <> '') and AudienceOpen and (FReactionRoomSeq = RoomSequence) then Exit;
  CloseWindow;
  if not RemoteBridgeIPC.PartyAudienceSupported then Exit;
  FReactionRoomSeq := RoomSequence;
  SetLength(Targets, PlayersPlay);
  SetLength(Performing, PlayersPlay);
  for I := 0 to High(Targets) do
  begin
    Targets[I] := Player[I].Name;
    Performing[I] := Party.TeamSingerParticipantId(I);
  end;
  // The relay caps a reaction window at ten minutes. Finish closes it earlier.
  OpenWindow(pakReaction, Targets, Performing, 600000);
end;

procedure TSongAudience.Reset;
begin
  CloseWindow;
  FAudienceLine := 0;
  FAudiencePending := -1;
  FAudienceUsed := false;
  FAudienceHide := false;
  FReactionCaption := false;
end;

function TSongAudience.Caption: UTF8String;
begin
  Result := '';
  if FAudienceHide then Result := Language.Translate('PARTY_SPECTATOR_CHALLENGE_ACTIVE')
  else if FReactionCaption then Result := ReactionSummary;
end;

procedure TSongAudience.Update(Playing, PlaybackSeeked: boolean);
var
  Position, First, Last: real;
  Phrase: PLine;
  Performing, Targets: TAudienceLabels;
  I: integer;
begin
  if FReactionCaption then
  begin
    // Check once a second for a late bridge connection, expiry or new room.
    if Playing and (GetTickCount64 >= FNextReactionCheck) then RefreshReactions;
    Exit;
  end;
  if AudienceRoundKind = pakCheer then
  begin
    AdvanceCheering(LyricsState.GetCurrentTime, Playing);
    Exit;
  end;
  if (AudienceRoundKind <> pakChallenge) or not Playing then Exit;
  Position := LyricsState.GetCurrentTime;
  if FAudienceHide and (Position >= FAudienceEnd) then FAudienceHide := false;
  if not RemoteBridgeIPC.PartyAudienceSupported then
  begin
    if FAudiencePending >= 0 then CloseWindow;
    FAudiencePending := -1;
    Exit;
  end;
  if Length(CurrentSong.Tracks) = 0 then Exit;
  if FAudiencePending >= 0 then
  begin
    if Position < FAudienceStart then Exit;
    if (Position < FAudienceEnd) and (AudienceCount(0) > 0) then
    begin
      FAudienceHide := true;
      FAudienceUsed := true;
    end;
    CloseWindow;
    FAudiencePending := -1;
  end;
  if FAudienceUsed or PlaybackSeeked then Exit;
  while FAudienceLine <= CurrentSong.Tracks[0].High do
  begin
    Phrase := @CurrentSong.Tracks[0].Lines[FAudienceLine];
    Inc(FAudienceLine);
    if Phrase.HighNote < 0 then Continue;
    First := GetTimeFromBeat(Phrase.Notes[0].StartBeat);
    Last := GetTimeFromBeat(Phrase.Notes[Phrase.HighNote].EndBeat);
    if (First - Position < 2.0) or (Last <= First) then Continue;
    if First - Position > 8.0 then
    begin
      Dec(FAudienceLine);
      Exit;
    end;
    SetLength(Targets, 1);
    Targets[0] := Language.Translate('PARTY_SPECTATOR_CHALLENGE_HIDE');
    SetLength(Performing, PlayersPlay);
    for I := 0 to High(Performing) do
      Performing[I] := Party.TeamSingerParticipantId(I);
    if OpenWindow(pakChallenge, Targets, Performing, Round((First - Position) * 1000)) then
    begin
      FAudiencePending := FAudienceLine - 1;
      FAudienceStart := First;
      FAudienceEnd := Last;
    end;
    Break;
  end;
end;

procedure TSongAudience.Seek(Position: real);
begin
  // Reactions span the song. Only challenges depend on a particular phrase.
  // A full restart resets and starts a new window in AnnounceRemoteSongStarted.
  case AudienceRoundKind of
    pakCheer: RoundCheer.Seek(Position);
    pakChallenge: Reset;
  end;
end;

procedure TSongAudience.Pause;
begin
  if FAudiencePending >= 0 then
  begin
    CloseWindow;
    FAudiencePending := -1;
  end;
end;

procedure TSongAudience.Finish(Playing: boolean);
begin
  if AudienceRoundKind = pakCheer then AdvanceCheering(LyricsState.GetCurrentTime, Playing);
  Reset;
end;

procedure SendSongAudienceCue(RemoteSongSeq: integer; const Phase, Caption: UTF8String; OnlyTeam: integer);
var
  Id: UTF8String;
  Packet: TJSONObject;
  Choir: TPartyChoirPhones;
  Phone: TPartyChoirPhone;
begin
  if (RemoteSongSeq <= 0) or not Assigned(RemoteBridgeIPC) then Exit;
  Packet := TJSONObject.Create(['type', 'party.cue', 'songSeq', RemoteSongSeq,
    'phase', Phase, 'text', Caption]);
  try
    Choir := Party.ScoredChoirRoster;
    for Phone in Choir do
    begin
      if (OnlyTeam <> 0) and (Phone.Team <> OnlyTeam) then Continue;
      Packet.Strings['targetPlayerId'] := Phone.Id;
      Packet.Strings['team'] := Party.RoundTeams[Phone.Team - 1].Name;
      Packet.Booleans['scored'] := true;
      RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
    end;
    if Length(Choir) > 0 then Exit;
    for Id in Party.AudienceCueTargets(OnlyTeam) do
    begin
      Packet.Strings['targetPlayerId'] := Id;
      RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
    end;
  finally Packet.Free; end;
end;

end.
