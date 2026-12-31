unit UScreenPartyQuiz;

{$mode delphi}{$H+}
{$I switches.inc}

interface

uses
  fpjson, sdl2, UMenu, UCommon, UPath, UPartyQuizMedia, UPartyQuizRules;

type
  TPartyQuizState = (pqPrepare, pqCountdown, pqOpening, pqOpen, pqTyping, pqDraining, pqClosing,
    pqReveal, pqFinished, pqUnavailable);

  TScreenPartyQuiz = class(TMenu)
  private
    FMedia: TPartyQuizMedia;
    FRules: TPartyQuizRules;
    FState: TPartyQuizState;
    FParticipants: TQuizParticipants;
    FFields: TQuizFields;
    FPoints: TQuizTeamPoints;
    FCandidates: TPathDynArray;
    FTitle, FDetails, FClock, FHint, FGuessText: integer;
    FTeamRows, FTeamSingers, FTeamScores: array[0..2] of integer;
    FVideoMode, FQuestion, FQuestionCount, FRoundId: integer;
    FAllowInstrumental, FPhoneQuiz, FPhoneBuzzer: boolean;
    FPhoneTurn: integer;
    FBuzzPlayer: UTF8String;
    FAttempted: array of boolean;
    FTeamPage, FBuzzTeam, FBuzzElapsed, FFieldIndex, FTeamsRemaining: integer;
    FGuess: array of UTF8String;
    FMiss: array[0..3] of record
      Caption, Value: integer;
      Started: QWord;
    end;
    FNextMiss: integer;
    FTypingDeadline, FReplayEndsAt: QWord;
    FId, FRoom: UTF8String;
    FCountdownEndsAt, FStartedAt, FAckDeadline, FRevealAt: QWord;
    function CanUseRoom: boolean;
    function ReadPhoneParticipants: boolean;
    procedure UseLocalParticipants;
    procedure PauseForGuess(NowTick: QWord);
    procedure ResumePhoneQuiz;
    procedure BeginLocalGuess(Team: integer);
    procedure EndLocalGuess(Submit: boolean);
    procedure UpdateLocalPrompt(Replaying: boolean);
    procedure ShowMisses;
    procedure DrawMisses;
    procedure DrawTeamScores;
    procedure TryNextQuestion;
    procedure StartQuestion;
    procedure SendState(const Phase: UTF8String);
    procedure CloseQuestion;
    procedure Reveal;
    procedure AdvanceAfterReveal;
    procedure Unavailable(const Reason: UTF8String = 'PARTY_QUIZ_UNAVAILABLE');
    procedure FinishRound;
  public
    property QuizState: TPartyQuizState read FState;
    function CancelInterrupted(const QuizId: UTF8String): boolean;
    procedure Receive(const MessageObject: TJSONObject);
    constructor Create; override;
    destructor Destroy; override;
    procedure OnShow; override;
    procedure OnHide; override;
    function Draw: boolean; override;
    function ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
      PressedDown: boolean; Repeated: boolean = false): boolean; override;
  end;

implementation

uses
  Math, SysUtils, UDisplay, UGraphic, ULanguage, UMain, UMenuBackground, UMusic, UParty,
  UPartyOptions, UPartyPhoneIdentity, URemoteBridgeIPC, UPlaylist, URenderer, UThemes,
  UUnicodeUtils;

const
  PrerollMs = 3000;
  GuessWindowMs = QuizGuessWindowMs;
  RevealMs = 6000;
  AckTimeoutMs = 5000;
  TypingWindowMs = 20000;
  ClueReplayMs = 3000;
  MissLifetimeMs = 4200;
  MissWidth = 212;
  TeamRowTop = 323;
  TeamRowHeight = 32;
  TeamBarX = 315;
  TeamBarWidth = 295;

constructor TScreenPartyQuiz.Create;
var
  Style: TThemeText;
  I: integer;
begin
  inherited;
  AddBackground(Theme.PartyNewRound.Background);
  Style := Theme.PartyNewRound.TextNextRoundNo;
  Style.ColR := 1;
  Style.ColG := 1;
  Style.ColB := 1;
  Style.Text := '';
  Style.X := RenderW div 2;
  Style.Y := 48;
  Style.Align := 1;
  Style.Size := 26;
  FTitle := AddText(Style);
  Text[FTitle].SingleLineWidth := 274;
  Style.Y := 430;
  Style.Size := 30;
  FClock := AddText(Style);
  Text[FClock].SingleLineWidth := 680;
  Style.Y := 480;
  Style.Size := 20;
  FDetails := AddText(Style);
  Text[FDetails].SingleLineWidth := 680;
  Style.Y := 502;
  FGuessText := AddText(Style);
  Text[FGuessText].SingleLineWidth := 680;
  Style.Y := 527;
  FHint := AddText(Style);
  Text[FHint].SingleLineWidth := 680;
  for I := 0 to High(FTeamRows) do
  begin
    Style.X := RenderW div 2 - 338;
    Style.Align := 0;
    Style.Size := 17;
    Style.Y := TeamRowTop + 1 + I * TeamRowHeight;
    FTeamRows[I] := AddText(Style);
    Text[FTeamRows[I]].SingleLineWidth := TeamBarX - 62 - 12;
    Inc(Style.Y, 15);
    Style.Size := 13;
    FTeamSingers[I] := AddText(Style);
    Text[FTeamSingers[I]].SingleLineWidth := TeamBarX - 62 - 12;
    Style.X := RenderW div 2 + 338;
    Style.Align := 2;
    Style.Size := 17;
    Dec(Style.Y, 8);
    FTeamScores[I] := AddText(Style);
  end;
  Style.Align := 0;
  Style.Reflection := false;
  Style.W := 0;
  Style.H := 0;
  for I := Low(FMiss) to High(FMiss) do
  begin
    Style.Size := 17;
    FMiss[I].Caption := AddText(Style);
    Text[FMiss[I].Caption].Visible := false;
    Text[FMiss[I].Caption].SingleLineWidth := MissWidth - 24;
    Text[FMiss[I].Caption].ColG := 0.62;
    Text[FMiss[I].Caption].ColB := 0.57;
    Style.Size := 23;
    FMiss[I].Value := AddText(Style);
    Text[FMiss[I].Value].Visible := false;
    Text[FMiss[I].Value].SingleLineWidth := MissWidth - 24;
  end;
  FMedia := TPartyQuizMedia.Create;
end;

destructor TScreenPartyQuiz.Destroy;
begin
  FMedia.Free;
  FRules.Free;
  inherited;
end;

function TScreenPartyQuiz.CanUseRoom: boolean;
var
  Connected: boolean;
  Code: UTF8String;
  Sequence, Players: integer;
begin
  if not Assigned(RemoteBridgeIPC) or not RemoteBridgeIPC.PartyQuizSupported then Exit(false);
  RemoteBridgeIPC.GetRoomStatus(Connected, Code, Sequence, Players);
  Result := Connected and (Code <> '') and ((FRoom = '') or (Code = FRoom));
  if Result then FRoom := Code;
end;

function TScreenPartyQuiz.ReadPhoneParticipants: boolean;
var
  Room: TPartyMicOwners;
  Roster: TPartyTeams;
  Person: TParty_PlayerInfo;
  Entry: TPartyMicOwner;
  Team, I: integer;
  Represented: boolean;
begin
  Result := false;
  FParticipants := nil;
  if not RemoteBridgeIPC.PartyMicOwners(Room) then Exit;
  Roster := Party.RoundTeams;
  for Team := 0 to High(Roster) do
  begin
    Represented := false;
    for Person in Roster[Team].Players do
      if Person.ParticipantId <> '' then
        for Entry in Room do
          if Entry.PlayerId = Person.ParticipantId then
          begin
            I := Length(FParticipants);
            SetLength(FParticipants, I + 1);
            FParticipants[I].Id := Entry.PlayerId;
            FParticipants[I].Team := Team;
            Represented := Represented or Entry.Connected;
            Break;
          end;
    if not Represented then Exit;
  end;
  Result := Length(Roster) > 0;
end;

procedure TScreenPartyQuiz.UseLocalParticipants;
var
  Team: integer;
begin
  FRoom := '';
  SetLength(FParticipants, Length(Party.RoundTeams));
  for Team := 0 to High(FParticipants) do
  begin
    FParticipants[Team].Id := 'local-team-' + IntToStr(Team + 1);
    FParticipants[Team].Team := Team;
  end;
end;

procedure TScreenPartyQuiz.OnShow;
var
  Mode, Option, Value: integer;
  Settings: TPartyOptionValues;
  Options: TPartyModeOptions;
begin
  inherited;
  SoundLib.PauseBgMusic;
  AudioPlayback.Stop;
  SetTextInput(false);
  FId := '';
  FRoom := '';
  FRoundId := Party.CurrentRound;
  FQuestion := 0;
  FQuestionCount := 3;
  FVideoMode := 0;
  FAllowInstrumental := true;
  FFields := nil;
  FPoints := nil;
  Text[FTitle].Text := Language.Translate('MODE_GUESSSONG_NAME');
  Text[FClock].Text := '';
  Text[FDetails].Text := '';
  Text[FHint].Visible := false;
  Text[FGuessText].Visible := false;
  FPhoneQuiz := false;
  FPhoneBuzzer := false;
  if not Party.IsPrivateQuiz then
  begin
    Unavailable;
    Exit;
  end;
  RemoteBridgeIPC.SendGameState('party_quiz', 0, 0);
  FPhoneQuiz := CanUseRoom and ReadPhoneParticipants;
  if not FPhoneQuiz then UseLocalParticipants;
  Mode := Party.Rounds[Party.CurrentRound].Mode;
  Settings := Party.Rounds[Party.CurrentRound].Options;
  Options := Party.Modes[Mode].Options;
  for Option := 0 to High(Options) do
  begin
    Value := Options[Option].DefaultValue;
    if Option < Length(Settings) then Value := Settings[Option];
    if Options[Option].Key = 'songs' then FQuestionCount := EnsureRange(Value, 1, 10)
    else if Options[Option].Key = 'audio' then FAllowInstrumental := Value = 1
    else if Options[Option].Key = 'video' then FVideoMode := EnsureRange(Value, 0, 3)
    else if Options[Option].Key = 'phone' then
      FPhoneBuzzer := FPhoneQuiz and (Value = 1) and RemoteBridgeIPC.PartyQuizSupported(true)
    else if Options[Option].Key = 'fields' then
    begin
      if Value <> 2 then
      begin
        SetLength(FFields, Length(FFields) + 1);
        FFields[High(FFields)] := 'artist';
      end;
      if Value <> 1 then
      begin
        SetLength(FFields, Length(FFields) + 1);
        FFields[High(FFields)] := 'title';
      end;
    end;
  end;
  if Length(FFields) = 0 then
  begin
    SetLength(FFields, 2);
    FFields[0] := 'artist';
    FFields[1] := 'title';
  end;
  FreeAndNil(FRules);
  FRules := TPartyQuizRules.Create;
  SetLength(FPoints, Length(Party.RoundTeams));
  FCandidates := PlaylistMan.PartySongFiles;
  FState := pqPrepare;
end;

procedure TScreenPartyQuiz.OnHide;
begin
  if FState = pqTyping then SetTextInput(false);
  FGuess := nil;
  CloseQuestion;
  FreeAndNil(FRules);
  if FState <> pqFinished then
  begin
    Party.CancelQuizRound(FRoundId);
    SoundLib.StartBgMusic;
  end;
  inherited;
end;

procedure TScreenPartyQuiz.TryNextQuestion;
var
  I: integer;
  Candidate: IPath;
begin
  if Length(FCandidates) = 0 then
  begin
    if FQuestion = 0 then Unavailable('PARTY_QUIZ_NO_SONGS') else FinishRound;
    Exit;
  end;
  I := Random(Length(FCandidates));
  Candidate := FCandidates[I];
  FCandidates[I] := FCandidates[High(FCandidates)];
  SetLength(FCandidates, Length(FCandidates) - 1);
  if not FMedia.Prepare(Candidate, FAllowInstrumental) then Exit;
  if not FRules.Start(FMedia.Song.Artist, FMedia.Song.Title, FFields,
    FParticipants, FMedia.HasInstrumental) then Exit;
  FNextMiss := 0;
  for I := Low(FMiss) to High(FMiss) do FMiss[I].Started := 0;
  Text[FHint].Text := FRules.HintFor(0);
  Inc(FQuestion);
  FCountdownEndsAt := GetTickCount64 + PrerollMs;
  Text[FClock].Text := Format(Language.Translate('PARTY_QUIZ_CLOCK'), [PrerollMs div 1000]);
  Text[FDetails].Text := Language.Translate('PARTY_QUIZ_READY');
  FState := pqCountdown;
end;

procedure TScreenPartyQuiz.StartQuestion;
begin
  FReplayEndsAt := 0;
  FTeamPage := 0;
  if not FPhoneQuiz then
  begin
    FAttempted := nil;
    SetLength(FAttempted, Length(FParticipants));
    FTeamsRemaining := Length(FParticipants);
    FStartedAt := GetTickCount64;
    FState := pqOpen;
    Exit;
  end;
  FPhoneTurn := 0;
  FBuzzPlayer := '';
  FBuzzElapsed := 0;
  FId := IntToHex(GetTickCount64, 16) + '-' + IntToStr(FQuestion);
  FState := pqOpening;
  FAckDeadline := GetTickCount64 + AckTimeoutMs;
  SendState('open');
end;

procedure TScreenPartyQuiz.SendState(const Phase: UTF8String);
var
  Packet, Answer: TJSONObject;
  Fields, Players: TJSONArray;
  Field: UTF8String;
  Participant: TQuizParticipant;
begin
  if not FPhoneQuiz or (FId = '') or not CanUseRoom then Exit;
  Packet := TJSONObject.Create(['type', 'party.quiz.state', 'quizId', FId, 'phase', Phase]);
  try
    if Phase <> 'clear' then
    begin
      Fields := TJSONArray.Create;
      Packet.Add('fields', Fields);
      for Field in FFields do Fields.Add(Field);
      Players := TJSONArray.Create;
      Packet.Add('eligiblePlayerIds', Players);
      for Participant in FParticipants do Players.Add(Participant.Id);
    end;
    if Phase = 'open' then
    begin
      // Advancing the relay closes just the answer turn. 'closed' would
      // seal the entire question. Keep the old turn locally until the ACK.
      if FPhoneBuzzer then Packet.Add('turn', FPhoneTurn + Ord(FState = pqDraining));
      if FState = pqTyping then
      begin
        Packet.Add('answerPlayerId', FBuzzPlayer);
        Packet.Add('remainingMs', TypingWindowMs);
      end
      else Packet.Add('remainingMs', GuessWindowMs - FBuzzElapsed);
    end
    else if (Phase = 'reveal') and (FState = pqReveal) then
    begin
      Answer := TJSONObject.Create;
      Packet.Add('answer', Answer);
      for Field in FFields do Answer.Add(Field, FRules.AnswerFor(Field));
    end;
    RemoteBridgeIPC.SendJsonMessage(Packet.AsJSON);
  finally
    Packet.Free;
  end;
end;

procedure TScreenPartyQuiz.CloseQuestion;
begin
  SendState('clear');
  FId := '';
  FMedia.StopAudio;
  FMedia.HideVideo;
end;

procedure TScreenPartyQuiz.Reveal;
var
  I: integer;
  Field, Answer: UTF8String;
  Points: TQuizTeamPoints;
begin
  if not FRules.Scores(Length(Party.RoundTeams), Points) then
  begin
    Unavailable;
    Exit;
  end;
  for I := 0 to High(Points) do Inc(FPoints[I], Points[I]);
  FTeamPage := 0;
  FRevealAt := GetTickCount64;
  FState := pqReveal;
  SendState('reveal');
  Answer := '';
  for Field in FFields do
  begin
    if Answer <> '' then Answer := Answer + ' - ';
    Answer := Answer + FRules.AnswerFor(Field);
  end;
  Text[FClock].Text := Answer;
end;

procedure TScreenPartyQuiz.AdvanceAfterReveal;
begin
  if FQuestion >= FQuestionCount then
    FinishRound
  else
  begin
    CloseQuestion;
    Text[FClock].Text := '';
    Text[FDetails].Text := '';
    FState := pqPrepare;
  end;
end;

procedure TScreenPartyQuiz.Unavailable(const Reason: UTF8String);
begin
  if FState = pqTyping then SetTextInput(false);
  CloseQuestion;
  FState := pqUnavailable;
  Text[FClock].Text := '';
  Text[FDetails].Text := Language.Translate(Reason);
end;

function TScreenPartyQuiz.CancelInterrupted(const QuizId: UTF8String): boolean;
begin
  Result := FPhoneQuiz and (QuizId <> '') and (FId = QuizId) and CanUseRoom;
  if Result then Unavailable('PARTY_QUIZ_CONNECTION_LOST');
end;

procedure TScreenPartyQuiz.Receive(const MessageObject: TJSONObject);
var
  Fields: TJSONObject;
  FieldObject: TJSONData;
  Reply: TJSONObject;
  Locked: TQuizFields;
  ArrayValue: TJSONArray;
  Phase, PlayerId, RequestId, Field, Artist, Title: UTF8String;
  Participant: TQuizParticipant;
  Allowed: boolean;
  Elapsed: integer;
  NowTick: QWord;

  function Answer(const Key: UTF8String): UTF8String;
  var
    Item: TJSONData;
  begin
    Result := '';
    Item := Fields.Find(Key);
    if Assigned(Item) and (Item.JSONType = jtString) then
      Result := Item.AsString;
    if (Length(Result) > 512) or (Pos(#0, Result) > 0) then Result := '';
  end;

begin
  if not FPhoneQuiz or (FId = '') or (MessageObject.Get('quizId', '') <> FId) or not CanUseRoom then Exit;
  if MessageObject.Get('type', '') = 'party.quiz.ack' then
  begin
    Phase := MessageObject.Get('phase', '');
    if (FState = pqOpening) and (Phase = 'open') then
    begin
      if not MessageObject.Get('accepted', false) then Unavailable
      else
      begin
        FStartedAt := GetTickCount64;
        FState := pqOpen;
      end;
    end
    else if FPhoneBuzzer and (FState in [pqOpen, pqTyping, pqDraining]) and (Phase = 'open') then
    begin
      if not MessageObject.Get('accepted', false) then Unavailable
      else if FState = pqDraining then
        // The relay sends accepted guesses before this ACK on the same connection.
        ResumePhoneQuiz
      else if FState = pqTyping then
        FTypingDeadline := GetTickCount64 + TypingWindowMs;
    end
    else if (FState = pqClosing) and (Phase = 'closed') then
    begin
      if MessageObject.Get('accepted', false) then Reveal else Unavailable;
    end;
    Exit;
  end;
  PlayerId := MessageObject.Get('playerId', '');
  RequestId := MessageObject.Get('requestId', '');
  if (RequestId = '') or (Length(RequestId) > 128) then Exit;
  Allowed := false;
  for Participant in FParticipants do
    if Participant.Id = PlayerId then Allowed := true;
  if not Allowed then Exit;
  if FPhoneBuzzer then
  begin
    // Each pause and resume invalidates packets still in flight from the previous turn.
    if MessageObject.Get('turn', -1) <> FPhoneTurn then Exit;
    NowTick := GetTickCount64;
    if MessageObject.Get('type', '') = 'party.quiz.buzz' then
    begin
      if (FState <> pqOpen) or (NowTick - FStartedAt >= GuessWindowMs) then Exit;
      FBuzzPlayer := PlayerId;
      PauseForGuess(NowTick);
      // The relay ACK identifies the phase but has no turn number. Wait
      // for this ACK before starting the timer and requesting another turn.
      FTypingDeadline := 0;
      FAckDeadline := NowTick + AckTimeoutMs;
      Inc(FPhoneTurn);
      SendState('open');
      Exit;
    end;
    // Relay validates submission time. The turn and player still have to match.
    if not (FState in [pqTyping, pqDraining]) or (PlayerId <> FBuzzPlayer) then Exit;
    Elapsed := FBuzzElapsed;
  end
  else
  begin
    if not (FState in [pqOpen, pqClosing]) then Exit;
    Elapsed := MessageObject.Get('elapsedMs', -1);
    if (Elapsed < 0) or (Elapsed >= GuessWindowMs) then Exit;
  end;
  if MessageObject.Get('type', '') <> 'party.quiz.guess' then Exit;
  FieldObject := MessageObject.Find('fields');
  if not (FieldObject is TJSONObject) then Exit;
  Fields := TJSONObject(FieldObject);
  Artist := '';
  Title := '';
  for Field in FFields do
    if Field = 'artist' then Artist := Answer('artist')
    else if Field = 'title' then Title := Answer('title');
  if (Artist = '') and (Title = '') then Exit;
  Locked := FRules.Guess(PlayerId, Artist, Title, Elapsed);
  ShowMisses;
  Reply := TJSONObject.Create(['type', 'party.quiz.result', 'quizId', FId,
    'requestId', RequestId, 'targetPlayerId', PlayerId]);
  try
    ArrayValue := TJSONArray.Create;
    Reply.Add('lockedFields', ArrayValue);
    for Field in Locked do ArrayValue.Add(Field);
    RemoteBridgeIPC.SendJsonMessage(Reply.AsJSON);
  finally
    Reply.Free;
  end;
  if FPhoneBuzzer and (FState = pqTyping) then
  begin
    ResumePhoneQuiz;
    SendState('open');
  end;
end;

procedure TScreenPartyQuiz.FinishRound;
begin
  FState := pqFinished;
  CloseQuestion;
  if Party.CompleteQuizRound(FRoundId, FPoints) then FadeTo(@ScreenPartyScore)
  else Unavailable;
end;

procedure TScreenPartyQuiz.PauseForGuess(NowTick: QWord);
begin
  FBuzzElapsed := NowTick - FStartedAt;
  FTypingDeadline := NowTick + TypingWindowMs;
  FMedia.PauseClue;
  FState := pqTyping;
end;

procedure TScreenPartyQuiz.ResumePhoneQuiz;
begin
  FStartedAt := GetTickCount64 - QWord(FBuzzElapsed);
  FMedia.ResumeClue(FStartedAt, FBuzzElapsed);
  FBuzzPlayer := '';
  Inc(FPhoneTurn);
  FState := pqOpen;
end;

procedure TScreenPartyQuiz.BeginLocalGuess(Team: integer);
var
  NowTick: QWord;
begin
  if (Team < 0) or (Team > High(FAttempted)) or FAttempted[Team] then Exit;
  NowTick := GetTickCount64;
  if (NowTick < FReplayEndsAt) or (NowTick - FStartedAt >= GuessWindowMs) then Exit;
  FAttempted[Team] := true;
  Dec(FTeamsRemaining);
  FBuzzTeam := Team;
  PauseForGuess(NowTick);
  FFieldIndex := 0;
  FGuess := nil;
  SetLength(FGuess, Length(FFields));
  SetTextInput(true);
end;

procedure TScreenPartyQuiz.EndLocalGuess(Submit: boolean);
var
  I, RewindElapsed: integer;
  NowTick: QWord;
  Artist, Title: UTF8String;
begin
  SetTextInput(false);
  if Submit then
  begin
    Artist := '';
    Title := '';
    for I := 0 to High(FFields) do
      if FFields[I] = 'artist' then Artist := FGuess[I]
      else if FFields[I] = 'title' then Title := FGuess[I];
    FRules.Guess(FParticipants[FBuzzTeam].Id, Artist, Title, FBuzzElapsed);
    ShowMisses;
  end;
  FGuess := nil;
  if FTeamsRemaining = 0 then
  begin
    FMedia.StopAudio;
    Reveal;
  end
  else
  begin
    RewindElapsed := Max(0, FBuzzElapsed - ClueReplayMs);
    NowTick := GetTickCount64;
    FStartedAt := NowTick - QWord(RewindElapsed);
    FReplayEndsAt := NowTick + QWord(FBuzzElapsed - RewindElapsed);
    FMedia.ResumeClue(FStartedAt, RewindElapsed);
    FState := pqOpen;
  end;
end;

procedure TScreenPartyQuiz.UpdateLocalPrompt(Replaying: boolean);
var
  NowTick: QWord;
  Field: UTF8String;
begin
  if FState = pqTyping then
  begin
    NowTick := GetTickCount64;
    if NowTick >= FTypingDeadline then
    begin
      EndLocalGuess(true);
      Exit;
    end;
    if FFields[FFieldIndex] = 'artist' then Field := Language.Translate('PARTY_QUIZ_ARTIST')
    else Field := Language.Translate('PARTY_QUIZ_TITLE');
    Text[FClock].Text := Format(Language.Translate('PARTY_QUIZ_CLOCK'),
      [(FTypingDeadline - NowTick + 999) div 1000]);
    Text[FDetails].Text := Language.Translate('PARTY_QUIZ_TYPE');
    Text[FGuessText].Text := Format('%s - %s  %s', [Party.RoundTeams[FBuzzTeam].Name, Field,
      FGuess[FFieldIndex]]);
    Text[FGuessText].Visible := true;
    Exit;
  end;
  if Length(FFields) = 2 then Field := Language.Translate('PARTY_QUIZ_BOTH')
  else if FFields[0] = 'artist' then Field := Language.Translate('PARTY_QUIZ_ARTIST')
  else Field := Language.Translate('PARTY_QUIZ_TITLE');
  Text[FClock].Text := Field + '  -  ' + Text[FClock].Text;
  if Replaying then Text[FDetails].Text := Language.Translate('PARTY_QUIZ_REPLAYING')
  else Text[FDetails].Text := Language.Translate('PARTY_QUIZ_BUZZ');
end;

procedure TScreenPartyQuiz.ShowMisses;
const
  Labels: array[TQuizField] of UTF8String = ('PARTY_QUIZ_ARTIST', 'PARTY_QUIZ_TITLE');
var
  Kind: TQuizField;
  Guess: UTF8String;
  I: integer;
  Tick: QWord;
  Duplicate: boolean;
begin
  Tick := GetTickCount64;
  for Kind := Low(TQuizField) to High(TQuizField) do
  begin
    Guess := FRules.LastMisses[Kind];
    if Guess = '' then Continue;
    for I := 1 to Length(Guess) do
      if Guess[I] < ' ' then Guess[I] := ' ';
    Duplicate := false;
    for I := Low(FMiss) to High(FMiss) do
      if (FMiss[I].Started <> 0) and (Tick - FMiss[I].Started < MissLifetimeMs) and
         (Text[FMiss[I].Value].Text = Guess) then Duplicate := true;
    if Duplicate then Continue;
    Text[FMiss[FNextMiss].Caption].Text := UCS4ToUTF8String($D7) + '  ' + Language.Translate(Labels[Kind]);
    Text[FMiss[FNextMiss].Value].Text := Guess;
    FMiss[FNextMiss].Started := Tick;
    FNextMiss := (FNextMiss + 1) mod Length(FMiss);
  end;
end;

procedure TScreenPartyQuiz.DrawMisses;
var
  Tick: QWord;
  N, I, Side: integer;
  X, Y, Age, Alpha: single;
  Bottom: array[0..1] of single;
begin
  Tick := GetTickCount64;
  Bottom[0] := TeamRowTop;
  Bottom[1] := TeamRowTop;
  // Newest first. Keep simultaneous guesses apart and the video center clear.
  for N := 1 to Length(FMiss) do
  begin
    I := (FNextMiss + Length(FMiss) - N) mod Length(FMiss);
    with FMiss[I] do
    begin
      Text[Caption].Visible := false;
      Text[Value].Visible := false;
      if Started = 0 then Continue;
      if not (FState in [pqOpen, pqTyping, pqDraining, pqClosing, pqReveal]) or
         (Tick - Started >= MissLifetimeMs) then
      begin
        Started := 0;
        Text[Value].Text := '';
        Continue;
      end;
      Age := (Tick - Started) / MissLifetimeMs;
      Alpha := Min(1.0, Min(Age * 20, (1 - Age) * 5));
      Side := I mod 2;
      X := RenderW div 2 - 358 + Side * (716 - MissWidth);
      Y := Min(Bottom[Side] - 62, TeamRowTop - 62 - 150 * Age);
      Bottom[Side] := Y;
      Renderer.DrawRoundedOutline(X, Y, 0, MissWidth, 51, 0.035, 0.045, 0.09,
        0.89 * Alpha, 0.18, 0, false, 0);
      Text[Caption].X := X + 12;
      Text[Caption].Y := Round(Y) + 5;
      Text[Caption].Alpha := Alpha;
      Text[Caption].Visible := true;
      Text[Value].X := X + 12;
      Text[Value].Y := Round(Y) + 20;
      Text[Value].Alpha := Alpha;
      Text[Value].Visible := true;
    end;
  end;
end;

procedure TScreenPartyQuiz.DrawTeamScores;
var
  I, Team, Points, BarY: integer;
  Roster: TPartyTeams;
  Singer: TParty_PlayerInfo;
  Caption, Names: UTF8String;
  Color: TRGB;
begin
  if not Assigned(FRules) then Exit;
  Roster := Party.RoundTeams;
  Renderer.DrawQuad(RenderW div 2 - 358, TeamRowTop - 1, 0, 716, TeamRowHeight * Min(Length(Roster), Length(FTeamRows)), 0, 0, 0, 0.75);
  for I := 0 to High(FTeamRows) do
  begin
    Team := FTeamPage * Length(FTeamRows) + I;
    if Team > High(Roster) then Break;
    Caption := Roster[Team].Name;
    if not FPhoneQuiz and (FState in [pqOpen, pqTyping]) then
    begin
      if FAttempted[Team] then Caption := Format(Language.Translate('PARTY_QUIZ_ATTEMPTED'), [Caption])
      else Caption := Format('%d  %s', [I + 1, Caption]);
    end;
    Names := '';
    for Singer in Roster[Team].Players do
    begin
      if Singer.Name = '' then Continue;
      if Names <> '' then Names := Names + ', ';
      Names := Names + Singer.Name;
    end;
    Points := FRules.TeamScore(Team);
    Text[FTeamRows[I]].Text := Caption;
    Text[FTeamRows[I]].Visible := true;
    Text[FTeamSingers[I]].Text := Names;
    Text[FTeamSingers[I]].Visible := (Names <> '') and (Names <> Roster[Team].Name);
    Text[FTeamScores[I]].Text := Format('%d / %d', [Points, QuizMaxPoints]);
    Text[FTeamScores[I]].Visible := true;
    BarY := TeamRowTop + 10 + I * TeamRowHeight;
    Renderer.DrawQuad(RenderW div 2 - 400 + TeamBarX, BarY, 0, TeamBarWidth, 9, 1, 1, 1, 0.22);
    if Points > 0 then
    begin
      Color := GetPlayerColor(Roster[Team].ColorIndex);
      Renderer.DrawQuad(RenderW div 2 - 400 + TeamBarX, BarY, 0, TeamBarWidth * Points / QuizMaxPoints, 9,
        Color.R, Color.G, Color.B, 1);
    end;
  end;
end;

function TScreenPartyQuiz.Draw: boolean;
var
  Elapsed, VideoElapsed, Row: integer;
  NowTick: QWord;
  Hint: UTF8String;
  Replaying: boolean;
begin
  Elapsed := 0;
  VideoElapsed := 0;
  for Row := 0 to High(FTeamRows) do
  begin
    Text[FTeamRows[Row]].Visible := false;
    Text[FTeamSingers[Row]].Visible := false;
    Text[FTeamScores[Row]].Visible := false;
  end;
  if ScreenAct = 1 then Text[FGuessText].Visible := false;
  if ShowFinish and (ScreenAct = 1) and not (FState in [pqFinished, pqUnavailable]) then
  begin
    if FPhoneQuiz and not CanUseRoom then Unavailable('PARTY_QUIZ_CONNECTION_LOST')
    else case FState of
      pqPrepare: TryNextQuestion;
      pqCountdown:
        begin
          NowTick := GetTickCount64;
          if NowTick >= FCountdownEndsAt then StartQuestion
          else Text[FClock].Text := Format(Language.Translate('PARTY_QUIZ_CLOCK'),
            [(FCountdownEndsAt - NowTick + 999) div 1000]);
        end;
      pqOpening, pqClosing:
        if GetTickCount64 >= FAckDeadline then Unavailable;
      pqOpen:
        begin
          NowTick := GetTickCount64;
          VideoElapsed := Min(GuessWindowMs, integer(NowTick - FStartedAt));
          Elapsed := VideoElapsed;
          Replaying := NowTick < FReplayEndsAt;
          // Replaying the clue never increases points or hides letters already shown.
          if Replaying then Elapsed := Max(Elapsed, FBuzzElapsed);
          if Elapsed >= GuessWindowMs then
          begin
            FMedia.StopAudio;
            if not FPhoneQuiz then Reveal
            else
            begin
              FState := pqClosing;
              FAckDeadline := GetTickCount64 + AckTimeoutMs;
              SendState('closed');
            end;
          end
          else
          begin
            if not FMedia.PlayClue(FStartedAt) then Unavailable
            else
            begin
              Text[FClock].Text := Format(Language.Translate('PARTY_QUIZ_CLOCK'),
                [(GuessWindowMs - Elapsed + 999) div 1000]);
              if FPhoneBuzzer then Text[FDetails].Text := Language.Translate('PARTY_QUIZ_PHONE_BUZZ')
              else if FPhoneQuiz then Text[FDetails].Text := Language.Translate('PARTY_QUIZ_WAIT')
              else UpdateLocalPrompt(Replaying);
              if Length(Party.RoundTeams) > Length(FTeamRows) then
                Text[FDetails].Text := Text[FDetails].Text + '  ' + Language.Translate('PARTY_QUIZ_MORE_TEAMS');
            end;
          end;
        end;
      pqTyping, pqDraining:
        begin
          Elapsed := FBuzzElapsed;
          VideoElapsed := Elapsed;
          if not FPhoneBuzzer then UpdateLocalPrompt(false)
          else
          begin
            NowTick := GetTickCount64;
            Text[FDetails].Text := Language.Translate('PARTY_QUIZ_PHONE_PAUSED');
            if (FState = pqDraining) or (FTypingDeadline = 0) then
            begin
              Text[FClock].Text := '';
              if NowTick >= FAckDeadline then Unavailable;
            end
            else if NowTick >= FTypingDeadline then
            begin
              FState := pqDraining;
              FAckDeadline := NowTick + AckTimeoutMs;
              Text[FClock].Text := '';
              SendState('open');
            end
            else
              Text[FClock].Text := Format(Language.Translate('PARTY_QUIZ_CLOCK'),
                [(FTypingDeadline - NowTick + 999) div 1000]);
          end;
        end;
      pqReveal:
        if GetTickCount64 - FRevealAt >= RevealMs then AdvanceAfterReveal;
    end;
  end;
  Text[FHint].Visible := FState in [pqCountdown, pqOpening, pqOpen, pqTyping, pqDraining];
  if Text[FHint].Visible and (ScreenAct = 1) then
  begin
    Hint := FRules.HintFor(Elapsed);
    if Text[FHint].Text <> Hint then Text[FHint].Text := Hint;
  end;
  if FState = pqReveal then
  begin
    Elapsed := Min(RevealMs, integer(GetTickCount64 - FRevealAt));
    if FQuestion < FQuestionCount then
      Text[FDetails].Text := Format(Language.Translate('PARTY_QUIZ_NEXT_SONG'),
        [(RevealMs - Elapsed + 999) div 1000])
    else Text[FDetails].Text := Format(Language.Translate('PARTY_QUIZ_RESULTS_IN'),
      [(RevealMs - Elapsed + 999) div 1000]);
    if Length(Party.RoundTeams) > Length(FTeamRows) then
      Text[FDetails].Text := Text[FDetails].Text + '  ' + Language.Translate('PARTY_QUIZ_MORE_TEAMS');
    VideoElapsed := Elapsed;
  end;
  if not TMenuBackground.SuppressDrawing then
  begin
    Renderer.SetClearColor(0, 0, 0, 1);
    Renderer.ClearFrameBuffer(CLEAR_COLOR or CLEAR_DEPTH);
  end;
  DrawBG;
  if not TMenuBackground.SuppressDrawing and (FState in [pqOpen, pqTyping, pqDraining, pqReveal]) then
  begin
    // Pump pending seeks and mpv events at the frozen clue position while typing.
    if ScreenAct = 1 then
      FMedia.DrawVideo(FVideoMode, VideoElapsed, FState = pqReveal, RenderW, RenderH)
    else
      FMedia.DrawCurrentVideo;
  end;
  Renderer.DrawQuad(RenderW div 2 - 145, 40, 0, 290, 43, 0, 0, 0, 0.75);
  if Text[FHint].Visible then Renderer.DrawQuad(RenderW div 2 - 358, 420, 0, 716, 132, 0, 0, 0, 0.75)
  else Renderer.DrawQuad(RenderW div 2 - 358, 420, 0, 716, 88, 0, 0, 0, 0.75);
  DrawMisses;
  if FState in [pqOpen, pqTyping, pqDraining, pqReveal] then DrawTeamScores;
  DrawFG;
  Result := true;
end;

procedure ConfirmLeaveQuiz(Leave: boolean; Data: Pointer);
var
  Quiz: TScreenPartyQuiz;
begin
  Quiz := TScreenPartyQuiz(Data);
  if Leave and (Quiz.FState <> pqFinished) and (Display.NextScreen = nil) then
    Quiz.FadeTo(@ScreenPartyNewRound, SoundLib.Back);
end;

procedure ReturnFromUnavailableQuiz(UseDuel: boolean; Data: Pointer);
var
  Quiz: TScreenPartyQuiz;
begin
  Quiz := TScreenPartyQuiz(Data);
  if Quiz.FState <> pqUnavailable then Exit;
  if UseDuel then Party.OfferRegularRound(true, true);
  Quiz.FadeTo(@ScreenPartyNewRound, SoundLib.Back);
end;

function TScreenPartyQuiz.ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean): boolean;
var
  Team, Len: integer;
  Character: UTF8String;
begin
  Result := true;
  if not PressedDown or Repeated then Exit;
  if (FState = pqTyping) and not FPhoneQuiz then
  begin
    if GetTickCount64 >= FTypingDeadline then EndLocalGuess(true)
    else if IsPrintableChar(CharCode) then
    begin
      Character := UCS4ToUTF8String(CharCode);
      if Length(FGuess[FFieldIndex]) + Length(Character) <= 512 then
        FGuess[FFieldIndex] := FGuess[FFieldIndex] + Character;
    end
    else case PressedKey of
      SDLK_BACKSPACE:
        begin
          Len := Length(FGuess[FFieldIndex]);
          while (Len > 0) and ((Ord(FGuess[FFieldIndex][Len]) and $C0) = $80) do Dec(Len);
          SetLength(FGuess[FFieldIndex], Max(0, Len - 1));
        end;
      SDLK_ESCAPE: EndLocalGuess(false);
      SDLK_RETURN:
        if FFieldIndex = High(FFields) then EndLocalGuess(true)
        else Inc(FFieldIndex);
    end;
    Exit;
  end;
  if not FPhoneQuiz and (FState = pqOpen) then
  begin
    Team := -1;
    case PressedKey of
      SDLK_1, SDLK_KP_1: Team := 0;
      SDLK_2, SDLK_KP_2: Team := 1;
      SDLK_3, SDLK_KP_3: Team := 2;
    end;
    if Team >= 0 then
    begin
      BeginLocalGuess(FTeamPage * Length(FTeamRows) + Team);
      Exit;
    end;
  end;
  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE:
      ScreenPopupCheck.ShowPopup(Language.Translate('PARTY_QUIZ_LEAVE'), ConfirmLeaveQuiz, Self, false);
    SDLK_LEFT:
      if FState in [pqOpen, pqReveal] then FTeamPage := Max(0, FTeamPage - 1);
    SDLK_RIGHT:
      if FState in [pqOpen, pqReveal] then
        FTeamPage := Min(High(Party.RoundTeams) div Length(FTeamRows), FTeamPage + 1);
    SDLK_RETURN:
      case FState of
        pqUnavailable:
          if Party.OfferRegularRound(false, true) then
            ScreenPopupCheck.ShowPopup(Language.Translate('PARTY_OFFER_DUEL'), ReturnFromUnavailableQuiz, Self, false)
          else
            FadeTo(@ScreenPartyNewRound, SoundLib.Back);
        pqReveal: AdvanceAfterReveal;
      end;
  end;
end;

end.
