unit UPartyQuizRules;

{$mode delphi}{$H+}
{$I switches.inc}

interface

uses
  UParty;

type
  TQuizFields = array of UTF8String;
  TQuizTeamPoints = array of integer;
  TQuizParticipant = record
    Id: UTF8String;
    Team: integer;
  end;
  TQuizParticipants = array of TQuizParticipant;
  TQuizField = (qfArtist, qfTitle);
  TQuizFieldSet = set of TQuizField;
  TQuizMisses = array[TQuizField] of UTF8String;
  TQuizHintLetter = record
    First, Count, RevealStep: integer;
  end;
  TQuizHintLetters = array of TQuizHintLetter;

  TPartyQuizRules = class
  private
    FStarted, FInstrumental: boolean;
    FAnswers: array[TQuizField] of UTF8String;
    FOriginalTitleKey: UTF8String;
    FHintAnswers: array[TQuizField] of UnicodeString;
    FHintLetters: array[TQuizField] of TQuizHintLetters;
    FHintText: UTF8String;
    FHintStep, FHintInterval, FHintRevealCount: integer;
    FPlayers: TQuizParticipants;
    FLocked: array of TQuizFieldSet;
    FAwards: array of array[TQuizField] of integer;
    FPointsPerField: integer;
    FMisses: TQuizMisses;
    procedure PrepareHints(const Artist, Title: UTF8String);
  public
    function Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
      const Participants: TQuizParticipants; Instrumental: boolean): boolean;
    function ClueFor(ElapsedMs: integer): UTF8String;
    function HintFor(ElapsedMs: integer): UTF8String;
    function AnswerFor(const Field: UTF8String): UTF8String;
    function Guess(const PlayerId, Artist, Title: UTF8String; ElapsedMs: integer): TQuizFields;
    property LastMisses: TQuizMisses read FMisses;
    function TeamScore(Team: integer): integer;
    function Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
  end;

procedure RegisterStockQuiz(Game: TPartyGame);

const
  QuizGuessWindowMs = 60000;
  QuizMaxPoints = 10000;

implementation

uses Character, Math, SysUtils, UUnicodeUtils;

const
  QuizFieldNames: array[TQuizField] of UTF8String = ('artist', 'title');

procedure RegisterStockQuiz(Game: TPartyGame);
var
  Mode: TParty_ModeInfo;

  procedure Add(const Key, Caption: UTF8String; DefaultValue: integer;
    const Values: array of integer; const Labels: array of UTF8String);
  var
    Index, I: integer;
  begin
    Index := Length(Mode.Options);
    SetLength(Mode.Options, Index + 1);
    Mode.Options[Index].Key := Key;
    Mode.Options[Index].LabelText := Caption;
    Mode.Options[Index].DefaultValue := DefaultValue;
    SetLength(Mode.Options[Index].Values, Length(Values));
    SetLength(Mode.Options[Index].ValueLabels, Length(Labels));
    for I := 0 to High(Values) do Mode.Options[Index].Values[I] := Values[I];
    for I := 0 to High(Labels) do Mode.Options[Index].ValueLabels[I] := Labels[I];
  end;

begin
  Game.DefaultModeInfo(Mode);
  Mode.Name := 'GuessSong';
  Mode.SessionOption := 'guess_song';
  Mode.CanParty := true;
  Mode.PrivateQuiz := true;
  Add('songs', 'PARTY_QUIZ_SONGS', 3, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10], []);
  Add('fields', 'PARTY_QUIZ_GUESS', 3, [1, 2, 3], ['PARTY_QUIZ_ARTIST', 'PARTY_QUIZ_TITLE', 'PARTY_QUIZ_BOTH']);
  Add('audio', 'PARTY_QUIZ_AUDIO', 1, [0, 1], ['PARTY_QUIZ_TWO_PHASE', 'PARTY_QUIZ_WITH_BACKING']);
  Add('video', 'PARTY_QUIZ_VIDEO', 1, [0, 1, 2, 3], ['PARTY_QUIZ_REVEAL', 'PARTY_QUIZ_ZOOM', 'PARTY_QUIZ_FINAL', 'OPTION_VALUE_OFF']);
  Add('phone', 'PARTY_QUIZ_PHONE', 0, [0, 1], ['PARTY_QUIZ_TYPING', 'PARTY_QUIZ_BUZZER']);
  Game.RegisterMode(Mode);
end;

function QuizAnswerKey(const Value: UTF8String): UTF8String;
var
  C: AnsiChar;
begin
  Result := '';
  for C in LowerCase(TransliterateToASCII(Value)) do
    if C in ['a'..'z', '0'..'9'] then Result := Result + C;
end;

procedure TPartyQuizRules.PrepareHints(const Artist, Title: UTF8String);
type
  TRevealPosition = record
    Field: TQuizField;
    Letter: integer;
  end;
var
  Positions: array of integer;
  Order: array of TRevealPosition;
  Position: TRevealPosition;
  Kind: TQuizField;
  Answer: UnicodeString;
  Category: TUnicodeCategory;
  I, J, Start, Count, Budget, Index: integer;

  procedure AdvanceCharacter;
  begin
    if TCharacter.IsHighSurrogate(Answer[I]) and (I < Length(Answer)) and
       TCharacter.IsLowSurrogate(Answer[I + 1]) then Inc(I);
    Inc(I);
  end;

begin
  FHintAnswers[qfArtist] := '';
  FHintAnswers[qfTitle] := '';
  if FAnswers[qfArtist] <> '' then FHintAnswers[qfArtist] := UTF8Decode(Artist);
  if FAnswers[qfTitle] <> '' then FHintAnswers[qfTitle] := UTF8Decode(Title);
  Order := nil;
  for Kind := Low(TQuizField) to High(TQuizField) do
  begin
    Answer := FHintAnswers[Kind];
    FHintLetters[Kind] := nil;
    SetLength(FHintLetters[Kind], Length(Answer));
    Count := 0;
    I := 1;
    while I <= Length(Answer) do
    begin
      Start := I;
      Category := TCharacter.GetUnicodeCategory(Answer, I);
      AdvanceCharacter;
      if not (Category in [TUnicodeCategory.ucUppercaseLetter, TUnicodeCategory.ucLowercaseLetter,
        TUnicodeCategory.ucTitlecaseLetter, TUnicodeCategory.ucModifierLetter,
        TUnicodeCategory.ucOtherLetter, TUnicodeCategory.ucDecimalNumber,
        TUnicodeCategory.ucLetterNumber, TUnicodeCategory.ucOtherNumber]) then Continue;
      while (I <= Length(Answer)) and (TCharacter.GetUnicodeCategory(Answer, I) in
        [TUnicodeCategory.ucNonSpacingMark, TUnicodeCategory.ucCombiningMark,
         TUnicodeCategory.ucEnclosingMark]) do AdvanceCharacter;
      FHintLetters[Kind][Count].First := Start;
      FHintLetters[Kind][Count].Count := I - Start;
      Inc(Count);
    end;
    SetLength(FHintLetters[Kind], Count);
    Budget := Max(0, Min(Count - 1, Max(1, (Count + 5) div 10)));
    SetLength(Positions, Count);
    for I := 0 to Count - 1 do Positions[I] := I;
    Index := Length(Order);
    SetLength(Order, Index + Budget);
    for I := 0 to Budget - 1 do
    begin
      J := I + Random(Count - I);
      Order[Index + I].Field := Kind;
      Order[Index + I].Letter := Positions[J];
      Positions[J] := Positions[I];
    end;
  end;
  for I := 0 to High(Order) do
  begin
    J := I + Random(Length(Order) - I);
    Position := Order[J];
    Order[J] := Order[I];
    FHintLetters[Position.Field][Position.Letter].RevealStep := I + 1;
  end;
  FHintStep := -1;
  FHintText := '';
  FHintRevealCount := Length(Order);
  // Spread the clue across the round, with time left to use the final letter.
  FHintInterval := Max(1, Min(QuizGuessWindowMs - 15000,
    (QuizGuessWindowMs - 5000) div Max(1, FHintRevealCount)));
end;

function TPartyQuizRules.HintFor(ElapsedMs: integer): UTF8String;
var
  Step, Next: integer;
  Kind: TQuizField;
  Answer, Mask: UnicodeString;
  Letter: TQuizHintLetter;
begin
  if not FStarted then Exit('');
  Step := Min(FHintRevealCount, Max(0, ElapsedMs) div FHintInterval);
  if Step = FHintStep then Exit(FHintText);
  Mask := '';
  for Kind := Low(TQuizField) to High(TQuizField) do
  begin
    Answer := FHintAnswers[Kind];
    if Answer = '' then Continue;
    if Mask <> '' then Mask := Mask + ' / ';
    Next := 1;
    for Letter in FHintLetters[Kind] do
    begin
      Mask := Mask + Copy(Answer, Next, Letter.First - Next);
      if (Letter.RevealStep > 0) and (Letter.RevealStep <= Step) then
        Mask := Mask + Copy(Answer, Letter.First, Letter.Count)
      else Mask := Mask + '_';
      Next := Letter.First + Letter.Count;
    end;
    Mask := Mask + Copy(Answer, Next, Length(Answer) - Next + 1);
  end;
  FHintStep := Step;
  FHintText := UTF8Encode(Mask);
  Result := FHintText;
end;

function TPartyQuizRules.AnswerFor(const Field: UTF8String): UTF8String;
var Kind: TQuizField;
begin
  if FStarted then
    for Kind := Low(TQuizField) to High(TQuizField) do
      if Field = QuizFieldNames[Kind] then Exit(UTF8Encode(FHintAnswers[Kind]));
  Result := '';
end;

function QuizTitle(const Title: UTF8String): UTF8String;
var
  Closers: UTF8String;
  I, Depth, Start: integer;
begin
  // Only discard balanced groups. A broken tag must not eat the rest of a title.
  Result := '';
  SetLength(Closers, Length(Title));
  Depth := 0;
  Start := 1;
  for I := 1 to Length(Title) do
    case Title[I] of
      '(', '[':
        begin
          if Depth = 0 then
            Result := TrimRight(Result + TrimLeft(Copy(Title, Start, I - Start))) + ' ';
          Inc(Depth);
          if Title[I] = '(' then Closers[Depth] := ')' else Closers[Depth] := ']';
        end;
      ')', ']':
        begin
          if (Depth = 0) or (Closers[Depth] <> Title[I]) then Exit(Trim(Title));
          Dec(Depth);
          if Depth = 0 then Start := I + 1;
        end;
    end;
  if Depth <> 0 then Exit(Trim(Title));
  Result := Trim(Result + TrimLeft(Copy(Title, Start, Length(Title))));
  if QuizAnswerKey(Result) = '' then Result := Trim(Title);
end;

function TPartyQuizRules.Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
  const Participants: TQuizParticipants; Instrumental: boolean): boolean;
var
  I: integer;
  Participant: TQuizParticipant;
  Field, DisplayTitle: UTF8String;
begin
  Result := false;
  FStarted := false;
  FMisses := Default(TQuizMisses);
  DisplayTitle := QuizTitle(Title);
  FOriginalTitleKey := QuizAnswerKey(Title);
  FAnswers[qfArtist] := '';
  FAnswers[qfTitle] := '';
  if Length(Fields) = 0 then Exit;
  for Field in Fields do
    if Field = 'artist' then
    begin
      FAnswers[qfArtist] := QuizAnswerKey(Artist);
      if FAnswers[qfArtist] = '' then Exit;
    end
    else if Field = 'title' then
    begin
      FAnswers[qfTitle] := QuizAnswerKey(DisplayTitle);
      if FAnswers[qfTitle] = '' then Exit;
    end
    else Exit;
  FPlayers := Copy(Participants);
  FLocked := nil;
  SetLength(FLocked, Length(FPlayers));
  FAwards := nil;
  I := -1;
  for Participant in FPlayers do I := Max(I, Participant.Team);
  SetLength(FAwards, I + 1);
  FPointsPerField := QuizMaxPoints div (Ord(FAnswers[qfArtist] <> '') + Ord(FAnswers[qfTitle] <> ''));
  FInstrumental := Instrumental;
  PrepareHints(Artist, DisplayTitle);
  FStarted := true;
  Exit(true);
end;

function TPartyQuizRules.ClueFor(ElapsedMs: integer): UTF8String;
begin
  if not FStarted or (ElapsedMs < 0) or (ElapsedMs >= QuizGuessWindowMs) then Exit('');
  if ElapsedMs >= 30000 then Exit('full');
  if FInstrumental and (ElapsedMs >= 15000) then Exit('instrumental');
  Result := 'melody';
end;

function TPartyQuizRules.Guess(const PlayerId, Artist, Title: UTF8String;
  ElapsedMs: integer): TQuizFields;
var
  I, Award, Team: integer;

  procedure AcceptIfCorrect(Kind: TQuizField; const Guess: UTF8String);
  var
    Key: UTF8String;
  begin
    if (FAnswers[Kind] = '') or (Kind in FLocked[I]) then Exit;
    Key := QuizAnswerKey(Guess);
    if (Key <> FAnswers[Kind]) and not ((Kind = qfTitle) and
       ((Key = FOriginalTitleKey) or (QuizAnswerKey(QuizTitle(Guess)) = FAnswers[Kind]))) then
    begin
      // Only submitted, unlocked misses are public. Avoid showing a correct
      // answer entered in the other box.
      if (Key <> '') and (Key <> FAnswers[qfArtist]) and (Key <> FAnswers[qfTitle]) and
         (Key <> FOriginalTitleKey) and ((FAnswers[qfTitle] = '') or
          (QuizAnswerKey(QuizTitle(Guess)) <> FAnswers[qfTitle])) then
        FMisses[Kind] := Trim(Guess);
      Exit;
    end;
    Include(FLocked[I], Kind);
    FAwards[Team][Kind] := Max(FAwards[Team][Kind], Award);
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := QuizFieldNames[Kind];
  end;
begin
  Result := nil;
  FMisses := Default(TQuizMisses);
  if not FStarted or (ElapsedMs < 0) or (ElapsedMs >= QuizGuessWindowMs) then Exit;
  Award := ((QuizGuessWindowMs - ElapsedMs) * FPointsPerField + QuizGuessWindowMs - 1) div QuizGuessWindowMs;
  for I := High(FPlayers) downto 0 do
    if FPlayers[I].Id = PlayerId then
    begin
      Team := FPlayers[I].Team;
      if Team >= 0 then
      begin
        AcceptIfCorrect(qfArtist, Artist);
        AcceptIfCorrect(qfTitle, Title);
      end;
      Exit;
    end;
end;

function TPartyQuizRules.TeamScore(Team: integer): integer;
begin
  if not FStarted or (Team < 0) or (Team > High(FAwards)) then Exit(0);
  Result := FAwards[Team][qfArtist] + FAwards[Team][qfTitle];
end;

function TPartyQuizRules.Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
var
  Team: integer;
begin
  Points := nil;
  Result := false;
  if not FStarted then Exit;
  SetLength(Points, TeamCount);
  for Team := 0 to Min(High(Points), High(FAwards)) do
    Points[Team] := TeamScore(Team);
  Exit(true);
end;

end.
