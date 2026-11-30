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

  TPartyQuizRules = class
  private
    FMode: TParty_ModeInfo;
    function GetPlugin(out Plugin: TLuaPlugin; out State: Plua_State): boolean;
  public
    constructor Create(const Mode: TParty_ModeInfo);
    function Start(const Artist, Title: UTF8String; const Fields: TQuizFields;
      const Participants: TQuizParticipants; Instrumental: boolean): boolean;
    function ClueFor(ElapsedMs: integer; Instrumental: boolean): UTF8String;
    function Guess(const PlayerId, Artist, Title: UTF8String; ElapsedMs: integer): TQuizFields;
    function Scores(TeamCount: integer; out Points: TQuizTeamPoints): boolean;
  end;

implementation

uses Math;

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
begin
  Result := false;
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
  Top: integer;
begin
  Result := '';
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
  Top, I: integer;
  Field: UTF8String;
begin
  Result := nil;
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
