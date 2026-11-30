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

  TPartyQuizRules = class
  private
    FStarted, FInstrumental: boolean;
    FAnswers: array[TQuizField] of UTF8String;
    FPlayers: TQuizParticipants;
    FLocked: array of TQuizFieldSet;
    FAwards: array of array[TQuizField] of integer;
  public
    function Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
      const Participants: TQuizParticipants; Instrumental: boolean): boolean;
    function ClueFor(ElapsedMs: integer): UTF8String;
    function Guess(const PlayerId, Artist, Title: UTF8String; ElapsedMs: integer): TQuizFields;
    function Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
  end;

procedure RegisterStockQuiz(Game: TPartyGame);

implementation

uses Math, SysUtils, UUnicodeUtils;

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
  Add('video', 'PARTY_QUIZ_VIDEO', 0, [0, 1, 2, 3], ['PARTY_QUIZ_REVEAL', 'PARTY_QUIZ_ZOOM', 'PARTY_QUIZ_FINAL', 'OPTION_VALUE_OFF']);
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

function QuizPhase(ElapsedMs: integer; Instrumental: boolean; out Award: integer): UTF8String;
begin
  Award := 0;
  if (ElapsedMs < 0) or (ElapsedMs >= 60000) then Exit('');
  if ElapsedMs >= 30000 then
  begin
    Award := 1;
    Exit('full');
  end;
  if Instrumental and (ElapsedMs >= 15000) then
  begin
    Award := 2;
    Exit('instrumental');
  end;
  Award := 3;
  Result := 'melody';
end;

function TPartyQuizRules.Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
  const Participants: TQuizParticipants; Instrumental: boolean): boolean;
var
  I: integer;
  Participant: TQuizParticipant;
  Field: UTF8String;
begin
  Result := false;
  FStarted := false;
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
      FAnswers[qfTitle] := QuizAnswerKey(Title);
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
  FInstrumental := Instrumental;
  FStarted := true;
  Exit(true);
end;

function TPartyQuizRules.ClueFor(ElapsedMs: integer): UTF8String;
var
  Award: integer;
begin
  Result := '';
  if FStarted then Result := QuizPhase(ElapsedMs, FInstrumental, Award);
end;

function TPartyQuizRules.Guess(const PlayerId, Artist, Title: UTF8String;
  ElapsedMs: integer): TQuizFields;
var
  I, Award, Team: integer;

  procedure AcceptIfCorrect(Kind: TQuizField; const Guess: UTF8String);
  begin
    if (FAnswers[Kind] = '') or (Kind in FLocked[I]) or
       (QuizAnswerKey(Guess) <> FAnswers[Kind]) then Exit;
    Include(FLocked[I], Kind);
    FAwards[Team][Kind] := Max(FAwards[Team][Kind], Award);
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := QuizFieldNames[Kind];
  end;
begin
  Result := nil;
  if not FStarted then Exit;
  QuizPhase(ElapsedMs, FInstrumental, Award);
  if Award = 0 then Exit;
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

function TPartyQuizRules.Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
var
  Team: integer;
begin
  Points := nil;
  Result := false;
  if not FStarted then Exit;
  SetLength(Points, TeamCount);
  for Team := 0 to Min(High(Points), High(FAwards)) do
    Points[Team] := FAwards[Team][qfArtist] + FAwards[Team][qfTitle];
  Exit(true);
end;

end.
