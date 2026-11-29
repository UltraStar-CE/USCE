unit UScreenPartyQuiz;

{$mode delphi}{$H+}
{$I switches.inc}

interface

uses
  fpjson, sdl2, UMenu, UCommon, UPath, UPartyQuizMedia, UPartyQuizRules;

type
  TPartyQuizState = (pqPrepare, pqOpening, pqOpen, pqClosing, pqReveal, pqUnavailable);

  TScreenPartyQuiz = class(TMenu)
  private
    FMedia: TPartyQuizMedia;
    FRules: TPartyQuizRules;
    FState: TPartyQuizState;
    FParticipants: TQuizParticipants;
    FFields: TQuizFields;
    FPoints: TQuizTeamPoints;
    FCandidates: TPathDynArray;
    FTitle, FDetails, FClock: integer;
    FVideoMode, FQuestion, FQuestionCount: integer;
    FAllowInstrumental: boolean;
    FId, FRoom: UTF8String;
    FStartedAt, FAckDeadline, FRevealAt: QWord;
    function CanUseRoom: boolean;
    function ReadParticipants: boolean;
    procedure TryNextQuestion;
    procedure SendState(const Phase: UTF8String);
    procedure CloseQuestion;
    procedure Reveal;
    procedure Unavailable(const Reason: UTF8String = 'PARTY_QUIZ_UNAVAILABLE');
    procedure FinishRound;
  public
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
  Math, SysUtils, UDisplay, UGraphic, ULanguage, UMenuBackground, UMusic, UParty,
  UPartyOptions, UPartyPhoneIdentity, URemoteBridgeIPC, UPlaylist, URenderer, UThemes;

const
  GuessWindowMs = 60000;
  AckTimeoutMs = 5000;

constructor TScreenPartyQuiz.Create;
var
  Style: TThemeText;
begin
  inherited;
  AddBackground(Theme.PartyNewRound.Background);
  Style := Theme.PartyNewRound.TextNextRoundNo;
  Style.ColR := 1;
  Style.ColG := 1;
  Style.ColB := 1;
  Style.Text := '';
  Style.X := 400;
  Style.Y := 48;
  Style.Align := 1;
  Style.Size := Max(24, Style.Size);
  FTitle := AddText(Style);
  Style.Y := 430;
  Style.Size := 30;
  FClock := AddText(Style);
  Style.Y := 480;
  Style.Size := 20;
  FDetails := AddText(Style);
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

function TScreenPartyQuiz.ReadParticipants: boolean;
var
  Room: TPartyMicOwners;
  Person: TParty_PlayerInfo;
  Entry: TPartyMicOwner;
  Team, I: integer;
begin
  Result := false;
  FParticipants := nil;
  if not RemoteBridgeIPC.PartyMicOwners(Room) then Exit;
  for Team := 0 to High(Party.Teams) do
    for Person in Party.Teams[Team].Players do
      if Person.ParticipantId <> '' then
        for Entry in Room do
          if Entry.PlayerId = Person.ParticipantId then
          begin
            I := Length(FParticipants);
            SetLength(FParticipants, I + 1);
            FParticipants[I].Id := Entry.PlayerId;
            FParticipants[I].Team := Team;
            Result := Result or Entry.Connected;
            Break;
          end;
end;

procedure TScreenPartyQuiz.OnShow;
var
  Mode, Option, Value: integer;
  Settings: TPartyOptionValues;
  Options: TPartyModeOptions;
begin
  inherited;
  AudioPlayback.Stop;
  FId := '';
  FRoom := '';
  FQuestion := 0;
  FQuestionCount := 3;
  FVideoMode := 0;
  FAllowInstrumental := true;
  FFields := nil;
  FPoints := nil;
  Text[FTitle].Text := Language.Translate('MODE_GUESSSONG_NAME');
  Text[FClock].Text := '';
  Text[FDetails].Text := '';
  if not Party.IsPrivateQuiz or not CanUseRoom or not ReadParticipants then
  begin
    Unavailable;
    Exit;
  end;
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
  FRules := TPartyQuizRules.Create(Party.Modes[Mode]);
  SetLength(FPoints, Length(Party.Teams));
  FCandidates := PlaylistMan.PartySongFiles;
  FState := pqPrepare;
end;

procedure TScreenPartyQuiz.OnHide;
begin
  CloseQuestion;
  FreeAndNil(FRules);
  inherited;
end;

procedure TScreenPartyQuiz.TryNextQuestion;
var
  I: integer;
  Candidate: IPath;
begin
  if Length(FCandidates) = 0 then
  begin
    if FQuestion = 0 then Unavailable else FinishRound;
    Exit;
  end;
  I := Random(Length(FCandidates));
  Candidate := FCandidates[I];
  FCandidates[I] := FCandidates[High(FCandidates)];
  SetLength(FCandidates, Length(FCandidates) - 1);
  if not FMedia.Prepare(Candidate, FAllowInstrumental) then Exit;
  if not FRules.Start(FMedia.Song.Artist, FMedia.Song.Title, FFields,
    FParticipants, FMedia.HasInstrumental) then Exit;
  Inc(FQuestion);
  FId := IntToHex(GetTickCount64, 16) + '-' + IntToStr(FQuestion);
  FState := pqOpening;
  FAckDeadline := GetTickCount64 + AckTimeoutMs;
  SendState('open');
end;

procedure TScreenPartyQuiz.SendState(const Phase: UTF8String);
var
  Packet: TJSONObject;
  Fields, Players: TJSONArray;
  Field: UTF8String;
  Participant: TQuizParticipant;
begin
  if (FId = '') or not CanUseRoom then Exit;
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
    if Phase = 'open' then Packet.Add('remainingMs', GuessWindowMs)
    else if (Phase = 'reveal') and (FState = pqReveal) then
      Packet.Add('answer', TJSONObject.Create(['artist', FMedia.Song.Artist, 'title', FMedia.Song.Title]));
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
  Points: TQuizTeamPoints;
  I: integer;
begin
  if not FRules.Scores(Length(Party.Teams), Points) then
  begin
    Unavailable;
    Exit;
  end;
  for I := 0 to High(Points) do Inc(FPoints[I], Points[I]);
  FRevealAt := GetTickCount64;
  FState := pqReveal;
  SendState('reveal');
  Text[FClock].Text := FMedia.Song.Artist + ' - ' + FMedia.Song.Title;
  Text[FDetails].Text := Language.Translate('PARTY_QUIZ_NEXT');
  if FVideoMode <> 3 then
    Text[FDetails].Text := Text[FDetails].Text + '  ' + Language.Translate('PARTY_QUIZ_SKIP_VIDEO');
end;

procedure TScreenPartyQuiz.Unavailable(const Reason: UTF8String);
begin
  CloseQuestion;
  FState := pqUnavailable;
  Text[FClock].Text := '';
  Text[FDetails].Text := Language.Translate(Reason);
end;

function TScreenPartyQuiz.CancelInterrupted(const QuizId: UTF8String): boolean;
begin
  Result := (QuizId <> '') and (FId = QuizId) and CanUseRoom;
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
  if (FId = '') or (MessageObject.Get('quizId', '') <> FId) or not CanUseRoom then Exit;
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
    else if (FState = pqClosing) and (Phase = 'closed') then
    begin
      if MessageObject.Get('accepted', false) then Reveal else Unavailable;
    end;
    Exit;
  end;
  if not (FState in [pqOpen, pqClosing]) then Exit;

  PlayerId := MessageObject.Get('playerId', '');
  RequestId := MessageObject.Get('requestId', '');
  Elapsed := MessageObject.Get('elapsedMs', -1);
  FieldObject := MessageObject.Find('fields');
  if not (FieldObject is TJSONObject) then Exit;
  Fields := TJSONObject(FieldObject);
  if (RequestId = '') or (Length(RequestId) > 128) or not Assigned(Fields) or
     (Elapsed < 0) or (Elapsed >= GuessWindowMs) then Exit;
  Allowed := false;
  for Participant in FParticipants do
    if Participant.Id = PlayerId then Allowed := true;
  if not Allowed then Exit;
  Artist := '';
  Title := '';
  for Field in FFields do
    if Field = 'artist' then Artist := Answer('artist')
    else if Field = 'title' then Title := Answer('title');
  Locked := FRules.Guess(PlayerId, Artist, Title, Elapsed);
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
end;

procedure TScreenPartyQuiz.FinishRound;
var
  Ranking: AParty_TeamRanking;
  Team, Other, Previous: integer;
  Distinct: boolean;
begin
  CloseQuestion;
  SetLength(Ranking, Length(FPoints));
  for Team := 0 to High(FPoints) do
  begin
    Ranking[Team].Team := Team;
    Ranking[Team].Rank := 1;
    for Other := 0 to High(FPoints) do
      if FPoints[Other] > FPoints[Team] then
      begin
        Distinct := true;
        for Previous := 0 to Other - 1 do
          if FPoints[Previous] = FPoints[Other] then Distinct := false;
        if Distinct then Inc(Ranking[Team].Rank);
      end;
  end;
  Party.SetRanking(Ranking);
  FadeTo(@ScreenPartyScore);
end;

function TScreenPartyQuiz.Draw: boolean;
var
  Elapsed: integer;
  Clue: UTF8String;
begin
  Elapsed := 0;
  if ShowFinish and (ScreenAct = 1) and (FState <> pqUnavailable) then
  begin
    if not CanUseRoom then Unavailable('PARTY_QUIZ_CONNECTION_LOST')
    else case FState of
      pqPrepare: TryNextQuestion;
      pqOpening, pqClosing:
        if GetTickCount64 >= FAckDeadline then Unavailable;
      pqOpen:
        begin
          Elapsed := Min(GuessWindowMs, integer(GetTickCount64 - FStartedAt));
          if Elapsed >= GuessWindowMs then
          begin
            FMedia.StopAudio;
            FState := pqClosing;
            FAckDeadline := GetTickCount64 + AckTimeoutMs;
            SendState('closed');
          end
          else
          begin
            Clue := FRules.ClueFor(Elapsed, FMedia.HasInstrumental);
            if (Clue = '') or not FMedia.PlayClue(Clue, Elapsed) then Unavailable
            else
            begin
              Text[FClock].Text := Format(Language.Translate('PARTY_QUIZ_CLOCK'),
                [(GuessWindowMs - Elapsed + 999) div 1000]);
              Text[FDetails].Text := Language.Translate('PARTY_QUIZ_WAIT');
              if FVideoMode in [1, 2] then
                Text[FDetails].Text := Text[FDetails].Text + '  ' + Language.Translate('PARTY_QUIZ_SKIP_VIDEO');
            end;
          end;
        end;
    end;
  end;
  if (ScreenAct = 1) and not TMenuBackground.SuppressDrawing then
  begin
    Renderer.SetClearColor(0, 0, 0, 1);
    Renderer.ClearFrameBuffer(CLEAR_COLOR or CLEAR_DEPTH);
  end;
  DrawBG;
  if (ScreenAct = 1) and not TMenuBackground.SuppressDrawing and (FState in [pqOpen, pqReveal]) then
  begin
    if FState = pqReveal then Elapsed := Min(GuessWindowMs, integer(GetTickCount64 - FRevealAt));
    FMedia.DrawVideo(FVideoMode, Elapsed, FState = pqReveal);
  end;
  Renderer.DrawQuad(255, 40, 0, 290, 43, 0, 0, 0, 0.75);
  Renderer.DrawQuad(42, 420, 0, 716, 88, 0, 0, 0, 0.75);
  DrawFG;
  Result := true;
end;

function TScreenPartyQuiz.ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean): boolean;
begin
  Result := true;
  if not PressedDown or Repeated then Exit;
  if (PressedKey = SDLK_V) or (CharCode = Ord('v')) or (CharCode = Ord('V')) then
  begin
    FMedia.HideVideo;
    Exit;
  end;
  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE: FadeTo(@ScreenPartyNewRound, SoundLib.Back);
    SDLK_Q: Result := false;
    SDLK_RETURN:
      case FState of
        pqUnavailable: FadeTo(@ScreenPartyNewRound, SoundLib.Back);
        pqReveal:
          if FQuestion >= FQuestionCount then FinishRound
          else
          begin
            CloseQuestion;
            Text[FClock].Text := '';
            Text[FDetails].Text := '';
            FState := pqPrepare;
          end;
      end;
  end;
end;

end.
