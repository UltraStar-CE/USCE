unit UPartyQuizRules;

{$mode delphi}{$H+}
{$I switches.inc}

interface

uses
  UParty, ULua, ULuaCore;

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
    FMode: TParty_ModeInfo;
    FStarted, FInstrumental: boolean;
    FAnswers: array[TQuizField] of UTF8String;
    FPlayers: TQuizParticipants;
    FLocked: array of TQuizFieldSet;
    FAwards: array of array[TQuizField] of integer;
    function GetPlugin(out Plugin: TLuaPlugin; out State: Plua_State): boolean;
  public
    constructor Create(const Mode: TParty_ModeInfo);
    function Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
      const Participants: TQuizParticipants; Instrumental: boolean): boolean;
    function ClueFor(ElapsedMs: integer; Instrumental: boolean): UTF8String;
    function Guess(const PlayerId, Artist, Title: UTF8String; ElapsedMs: integer): TQuizFields;
    function Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
  end;

procedure RegisterStockQuiz(Game: TPartyGame);

implementation

uses Math, SysUtils, UPartyOptions, UUnicodeUtils;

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

constructor TPartyQuizRules.Create(const Mode: TParty_ModeInfo);
begin
  inherited Create;
  FMode := Mode;
end;

function TPartyQuizRules.GetPlugin(out Plugin: TLuaPlugin; out State: Plua_State): boolean;
begin
  State := nil;
  Plugin := nil;
  if not Party.OwnsCurrentRound(FMode.Parent) then Exit(false);
  Plugin := LuaCore.GetPluginById(FMode.Parent);
  if Assigned(Plugin) then State := Plugin.LuaState;
  Result := Assigned(State) and lua_checkstack(State, 12);
end;

function TPartyQuizRules.Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
  const Participants: TQuizParticipants; Instrumental: boolean): boolean;
var
  Plugin: TLuaPlugin;
  State: Plua_State;
  Top, I: integer;
  Participant: TQuizParticipant;
  Field: UTF8String;
begin
  Result := false;
  if FMode.Parent < 0 then
  begin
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
  if not GetPlugin(Plugin, State) then Exit;
  Top := lua_gettop(State);
  try
    lua_createtable(State, 0, 5);
    lua_pushstring(State, PChar(Artist));
    lua_setfield(State, -2, 'artist');
    lua_pushstring(State, PChar(Title));
    lua_setfield(State, -2, 'title');
    lua_pushboolean(State, Instrumental);
    lua_setfield(State, -2, 'hasInstrumental');
    lua_createtable(State, Length(Fields), 0);
    for I := 0 to High(Fields) do
    begin
      lua_pushinteger(State, I + 1);
      lua_pushstring(State, PChar(Fields[I]));
      lua_settable(State, -3);
    end;
    lua_setfield(State, -2, 'fields');
    lua_createtable(State, 0, Length(Participants));
    for Participant in Participants do
    begin
      lua_pushinteger(State, Participant.Team + 1);
      lua_setfield(State, -2, PChar(Participant.Id));
    end;
    lua_setfield(State, -2, 'teamsByPlayerId');
    Result := Plugin.CallFunctionByName(FMode.Functions.QuizStart, 1, 1) and
      (lua_type(State, -1) = LUA_TBOOLEAN) and lua_toboolean(State, -1);
  finally
    if Plugin.LuaState = State then lua_settop(State, Top);
  end;
end;

function TPartyQuizRules.ClueFor(ElapsedMs: integer; Instrumental: boolean): UTF8String;
var
  Plugin: TLuaPlugin;
  State: Plua_State;
  Top, Award: integer;
begin
  Result := '';
  if FMode.Parent < 0 then
  begin
    if FStarted then Result := QuizPhase(ElapsedMs, FInstrumental, Award);
    Exit;
  end;
  if not GetPlugin(Plugin, State) then Exit;
  Top := lua_gettop(State);
  try
    lua_pushinteger(State, ElapsedMs);
    lua_pushboolean(State, Instrumental);
    if Plugin.CallFunctionByName(FMode.Functions.QuizPhase, 2, 2) and
       (lua_type(State, -2) = LUA_TSTRING) then
      Result := lua_tostring(State, -2);
  finally
    if Plugin.LuaState = State then lua_settop(State, Top);
  end;
end;

function TPartyQuizRules.Guess(const PlayerId, Artist, Title: UTF8String;
  ElapsedMs: integer): TQuizFields;
var
  Plugin: TLuaPlugin;
  State: Plua_State;
  Top, I, Award, Team: integer;
  Field: UTF8String;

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
  if FMode.Parent < 0 then
  begin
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
    Exit;
  end;
  if not GetPlugin(Plugin, State) then Exit;
  Top := lua_gettop(State);
  try
    lua_pushstring(State, PChar(PlayerId));
    lua_createtable(State, 0, 2);
    if Artist <> '' then
    begin
      lua_pushstring(State, PChar(Artist));
      lua_setfield(State, -2, 'artist');
    end;
    if Title <> '' then
    begin
      lua_pushstring(State, PChar(Title));
      lua_setfield(State, -2, 'title');
    end;
    lua_pushinteger(State, ElapsedMs);
    if not Plugin.CallFunctionByName(FMode.Functions.QuizGuess, 3, 1) or
       not lua_istable(State, -1) then Exit;
    for I := 1 to Min(2, integer(lua_objlen(State, -1))) do
    begin
      lua_pushinteger(State, I);
      lua_gettable(State, -2);
      Field := '';
      if lua_type(State, -1) = LUA_TSTRING then Field := lua_tostring(State, -1);
      lua_pop(State, 1);
      if ((Field = 'artist') and (Artist <> '')) or ((Field = 'title') and (Title <> '')) then
        if (Length(Result) = 0) or (Result[0] <> Field) then
        begin
          SetLength(Result, Length(Result) + 1);
          Result[High(Result)] := Field;
        end;
    end;
  finally
    if Plugin.LuaState = State then lua_settop(State, Top);
  end;
end;

function TPartyQuizRules.Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
var
  Plugin: TLuaPlugin;
  State: Plua_State;
  Top, Team: integer;
begin
  Points := nil;
  Result := false;
  if FMode.Parent < 0 then
  begin
    if not FStarted then Exit;
    SetLength(Points, TeamCount);
    for Team := 0 to Min(High(Points), High(FAwards)) do
      Points[Team] := FAwards[Team][qfArtist] + FAwards[Team][qfTitle];
    Exit(true);
  end;
  if not GetPlugin(Plugin, State) then Exit;
  Top := lua_gettop(State);
  try
    if not Plugin.CallFunctionByName(FMode.Functions.QuizScores, 0, 1) or
       not lua_istable(State, -1) then Exit;
    SetLength(Points, TeamCount);
    for Team := 0 to High(Points) do
    begin
      lua_pushinteger(State, Team + 1);
      lua_gettable(State, -2);
      if lua_isnumber(State, -1) then
        Points[Team] := EnsureRange(lua_tointeger(State, -1), 0, 6);
      lua_pop(State, 1);
    end;
    Result := true;
  finally
    if Plugin.LuaState = State then lua_settop(State, Top);
  end;
end;

end.
