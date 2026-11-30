{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL$
 * $Id$
 *}

unit ULuaParty;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses ULua;

{ lua c functions from Party table. Enables creating of party modes w/ lua scripts }

{ Party.Register - register party mode at party manager
  arguments: info: table
                   Name: String;          //< Name used as identifier (language strings, etc.). Has to be set.
                   CanNonParty: Boolean   //< mode is playable when not in party mode. defaulted to false if not set
                   CanParty: Boolean      //< mode is playable in party mode. defaulted to false if not set
                   PlayerCount: Table     //< playable with one, two, three etc. players per team. defaulted to no restrictions if not set. (use table constructor e.g. {1, 2, 3) means playable w/ 1, 2 or three players)
                   TeamCount: Table       //< playable with one, two, three etc. different teams. defaulted to no restrictions if not set. (use table constructor e.g. {1, 2, 3) means playable w/ 1, 2 or three players)

                   BeforeSongSelect: String   //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)
                   AfterSongSelect: String    //< name of global that will be called after song is selected (if nil, not callable or returns true, default action will be executed)

                   BeforeSing: String         //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)
                   OnSing: String             //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)
                   OnLine: String             //< optional per-finalized-line checkpoint callback
                   RawHighscores: Boolean     //< allow eligible solo singer scores for line modes
                   AfterSing: String          //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)}
function ULuaParty_Register(L: Plua_State): Integer; cdecl;

{ Party.GameFinished - returns true if no party game is running or all rounds
  of current game were played }
function ULuaParty_GameFinished(L: Plua_State): Integer; cdecl;

(* Party.SetRoundRanking - sets ranking of current party round,
  arguments: Ranking: table
  ranking of team i is the value (integer from 1 to number of teams) of the
  table with index [i: number].
  you may call this function in the following way:
    Party.SetRoundRanking({3, 1, 2});
    this means: team 1 is ranked third, team 2 is ranked first and team 3 is
    ranked second.
  if no party game is started or party game is finished
  it will raise an error *)
function ULuaParty_SetRoundRanking(L: Plua_State): Integer; cdecl;

{ Party.GetTeams - returns a table with all information and structure as
  in the TPartyGame.Teams array }
function ULuaParty_GetTeams(L: Plua_State): Integer; cdecl;

{ Party.SetTeams - changes all fields from TPartyGame.Teams that have been
  set in the table given as first argument}
function ULuaParty_SetTeams(L: Plua_State): Integer; cdecl;
function ULuaParty_GetOption(L: Plua_State): Integer; cdecl;
function ULuaParty_VoidRound(L: Plua_State): Integer; cdecl;
function ULuaParty_SetLineCheckpointEnabled(L: Plua_State): Integer; cdecl;
function ULuaParty_SetTeamVoices(L: Plua_State): Integer; cdecl;
function ULuaParty_SetSharedLines(L: Plua_State): Integer; cdecl;
function ULuaParty_ConfigureSingingRules(L: Plua_State): Integer; cdecl;
function ULuaParty_GetMaxTeamVoices(L: Plua_State): Integer; cdecl;
function ULuaParty_GetSingerGroups(L: Plua_State): Integer; cdecl;
function ULuaParty_GetPassMicRoster(L: Plua_State): Integer; cdecl;
function ULuaParty_SupportsPassMedley(L: Plua_State): Integer; cdecl;
function ULuaParty_SupportsSpeedChanges(L: Plua_State): Integer; cdecl;
function ULuaParty_SetRoundUnavailable(L: Plua_State): Integer; cdecl;

function ULuaParty_SupportsPrivateQuiz(L: Plua_State): Integer; cdecl;

const
  ULuaParty_Lib_f: array [0..17] of lual_reg = (
    (name:'Register'; func:ULuaParty_Register),
    (name:'GameFinished'; func:ULuaParty_GameFinished),
    (name:'SetRoundRanking'; func:ULuaParty_SetRoundRanking),
    (name:'GetTeams'; func:ULuaParty_GetTeams),
    (name:'SetTeams'; func:ULuaParty_SetTeams),
    (name:'GetOption'; func:ULuaParty_GetOption),
    (name:'VoidRound'; func:ULuaParty_VoidRound),
    (name:'SetLineCheckpointEnabled'; func:ULuaParty_SetLineCheckpointEnabled),
    (name:'SetTeamVoices'; func:ULuaParty_SetTeamVoices),
    (name:'SetSharedLines'; func:ULuaParty_SetSharedLines),
    (name:'ConfigureSingingRules'; func:ULuaParty_ConfigureSingingRules),
    (name:'GetMaxTeamVoices'; func:ULuaParty_GetMaxTeamVoices),
    (name:'GetSingerGroups'; func:ULuaParty_GetSingerGroups),
    (name:'GetPassMicRoster'; func:ULuaParty_GetPassMicRoster),
    (name:'SupportsPassMedley'; func:ULuaParty_SupportsPassMedley),
    (name:'SupportsSpeedChanges'; func:ULuaParty_SupportsSpeedChanges),
    (name:'SetRoundUnavailable'; func:ULuaParty_SetRoundUnavailable),
    (name:'SupportsPrivateQuiz'; func:ULuaParty_SupportsPrivateQuiz)
  );

implementation
uses ULuaCore, ULuaUtils, UCommon, UParty, UPartyOptions, UPartyRace, UVoiceParts, SysUtils;

function ULuaParty_SupportsPrivateQuiz(L: Plua_State): Integer; cdecl;
begin
  lua_pushboolean(L, true);
  Result := 1;
end;

function ReadModeOptions(L: Plua_State; out Options: TPartyModeOptions): boolean;
var
  I, J, Count, ValueCount, K: integer;
  Index, LabelValue, LabelIndex: integer;
  FoundDefault: boolean;

  function ReadInteger(out Value: integer): boolean;
  var
    Number: lua_Number;
  begin
    Result := false;
    if lua_type(L, -1) <> LUA_TNUMBER then Exit;
    Number := lua_tonumber(L, -1);
    if (Number < Low(integer)) or (Number > High(integer)) or not (Number = Number) then Exit;
    if Number <> Trunc(Number) then Exit;
    Value := Trunc(Number);
    Result := true;
  end;

begin
  Result := false;
  if not lua_istable(L, -1) or (lua_objlen(L, -1) > High(integer)) then Exit;
  Count := lua_objlen(L, -1);
  Index := lua_gettop(L);
  SetLength(Options, Count);
  for I := 0 to Count - 1 do
  begin
    lua_rawgeti(L, Index, I + 1);
    if not lua_istable(L, -1) then Exit;
    with Options[I] do
    begin
      lua_getfield(L, -1, 'key');
      if lua_type(L, -1) <> LUA_TSTRING then Exit;
      Key := lua_tostring(L, -1);
      lua_pop(L, 1);
      if Key = '' then Exit;
      for K := 0 to I - 1 do
        if Options[K].Key = Key then Exit;

      lua_getfield(L, -1, 'label');
      if lua_type(L, -1) <> LUA_TSTRING then Exit;
      LabelText := lua_tostring(L, -1);
      lua_pop(L, 1);
      if LabelText = '' then Exit;

      lua_getfield(L, -1, 'default');
      if not ReadInteger(DefaultValue) then Exit;
      lua_pop(L, 1);

      lua_getfield(L, -1, 'values');
      if not lua_istable(L, -1) or (lua_objlen(L, -1) > High(integer)) then Exit;
      ValueCount := lua_objlen(L, -1);
      SetLength(Values, ValueCount);
      FoundDefault := false;
      for J := 0 to ValueCount - 1 do
      begin
        lua_rawgeti(L, -1, J + 1);
        if not ReadInteger(Values[J]) then Exit;
        lua_pop(L, 1);
        for K := 0 to J - 1 do
          if Values[K] = Values[J] then Exit;
        FoundDefault := FoundDefault or (Values[J] = DefaultValue);
      end;
      if not FoundDefault then Exit;
      lua_pop(L, 1);

      lua_getfield(L, -1, 'labels');
      if not lua_isnil(L, -1) then
      begin
        if not lua_istable(L, -1) then Exit;
        SetLength(ValueLabels, ValueCount);
        lua_pushnil(L);
        while lua_next(L, -2) <> 0 do
        begin
          if lua_type(L, -1) <> LUA_TSTRING then Exit;
          lua_pushvalue(L, -2);
          if not ReadInteger(LabelValue) then Exit;
          lua_pop(L, 1);
          LabelIndex := PartyOptionIndex(Options[I], LabelValue);
          if LabelIndex < 0 then Exit;
          ValueLabels[LabelIndex] := lua_tostring(L, -1);
          if ValueLabels[LabelIndex] = '' then Exit;
          lua_pop(L, 1);
        end;
      end;
      lua_pop(L, 1);

      lua_getfield(L, -1, 'maximum');
      if not lua_isnil(L, -1) then
      begin
        if lua_type(L, -1) <> LUA_TSTRING then Exit;
        MaximumKey := lua_tostring(L, -1);
        if MaximumKey = '' then Exit;
      end;
      lua_pop(L, 1);
    end;
    lua_pop(L, 1);
  end;
  Result := PartyOptionsValid(Options);
end;

function ULuaParty_GetOption(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
  Key: UTF8String;
  Value: integer;
begin
  Owner := Lua_GetOwner(L);
  Key := luaL_checkstring(L, 1);
  if Assigned(Owner) and Party.CurrentModeOption(Owner.Id, Key, Value) then
    lua_pushinteger(L, Value)
  else
    lua_pushnil(L);
  Result := 1;
end;


function ULuaParty_VoidRound(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
begin
  Owner := Lua_GetOwner(L);
  lua_pushboolean(L, Assigned(Owner) and Party.VoidRound(Owner.Id));
  Result := 1;
end;

function ULuaParty_SetLineCheckpointEnabled(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
begin
  luaL_checktype(L, 1, LUA_TBOOLEAN);
  Owner := Lua_GetOwner(L);
  lua_pushboolean(L, Assigned(Owner) and Party.SetLineCheckpointEnabled(Owner.Id, lua_toboolean(L, 1)));
  Result := 1;
end;

function ULuaParty_SetTeamVoices(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
  Voices: lua_Number;
begin
  Owner := Lua_GetOwner(L);
  Voices := luaL_checknumber(L, 1);
  lua_pushboolean(L, Assigned(Owner) and (Voices >= 1) and (Voices <= SupportedSongVoices) and
    (Voices = Trunc(Voices)) and
    Party.SetTeamVoices(Owner.Id, Trunc(Voices)));
  Result := 1;
end;

function ULuaParty_SetSharedLines(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
begin
  Owner := Lua_GetOwner(L);
  if Assigned(Owner) and Party.SetSharedLines(Owner.Id) then
    lua_pushinteger(L, Party.TeamVoiceCount)
  else
    lua_pushnil(L);
  Result := 1;
end;

{ ConfigureSingingRules(voices, cues, target, handicap[, legacyRanking])
  Call in PrepareRound. Target 0 leaves scoring and ranking to Lua. }
function ULuaParty_ConfigureSingingRules(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
  Voices, Cues, Target: lua_Number;
begin
  Owner := Lua_GetOwner(L);
  Voices := luaL_checknumber(L, 1);
  Cues := luaL_checknumber(L, 2);
  Target := luaL_checknumber(L, 3);
  luaL_checktype(L, 4, LUA_TBOOLEAN);
  if lua_gettop(L) >= 5 then luaL_checktype(L, 5, LUA_TBOOLEAN);
  lua_pushboolean(L, Assigned(Owner) and (Voices >= 1) and (Voices <= SupportedSongVoices) and
    (Cues >= 0) and (Cues <= 3) and (Target >= 0) and (Target <= PartyRaceFull) and
    (Voices = Trunc(Voices)) and (Cues = Trunc(Cues)) and (Target = Trunc(Target)) and
    Party.ConfigureSingingRules(Owner.Id, Trunc(Voices), Trunc(Cues), Trunc(Target),
      lua_toboolean(L, 4), lua_toboolean(L, 5)));
  Result := 1;
end;

function ULuaParty_GetMaxTeamVoices(L: Plua_State): Integer; cdecl;
begin
  lua_pushinteger(L, SupportedSongVoices);
  Result := 1;
end;

function ULuaParty_GetSingerGroups(L: Plua_State): Integer; cdecl;
var
  Team, Voice, Voices: integer;
  Singer: UTF8String;
begin
  Voices := Party.TeamVoiceCount;
  lua_createtable(L, Length(Party.RoundTeams), 0);
  for Team := 0 to High(Party.RoundTeams) do
  begin
    lua_pushinteger(L, Team + 1);
    lua_createtable(L, 0, 3);
    lua_pushstring(L, PChar(Party.RoundTeams[Team].Name));
    lua_setfield(L, -2, 'name');
    lua_createtable(L, Voices, 0);
    for Voice := 0 to Voices - 1 do
    begin
      lua_pushinteger(L, Voice + 1);
      lua_pushinteger(L, Team * Voices + Voice + 1);
      lua_settable(L, -3);
    end;
    lua_setfield(L, -2, 'members');
    lua_createtable(L, Voices, 0);
    for Voice := 0 to Voices - 1 do
    begin
      Singer := Party.TeamSingerName(Team, Voice);
      lua_pushinteger(L, Voice + 1);
      lua_pushstring(L, PChar(Singer));
      lua_settable(L, -3);
    end;
    lua_setfield(L, -2, 'singers');
    lua_settable(L, -3);
  end;
  Result := 1;
end;

function ULuaParty_GetPassMicRoster(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
  Team, Singer: integer;
  Names: TUTF8StringDynArray;
begin
  Result := 0;
  Owner := Lua_GetOwner(L);
  if not Assigned(Owner) or not Party.OwnsCurrentRound(Owner.Id) or not Party.IsPassMicRound then Exit;
  lua_createtable(L, Length(Party.RoundTeams), 0);
  for Team := 0 to High(Party.RoundTeams) do
  begin
    Names := Party.PassMicRoster(Team);
    lua_pushinteger(L, Team + 1);
    lua_createtable(L, Length(Names), 0);
    for Singer := 0 to High(Names) do
    begin
      lua_pushinteger(L, Singer + 1);
      lua_pushstring(L, PChar(Names[Singer]));
      lua_settable(L, -3);
    end;
    lua_settable(L, -3);
  end;
  Result := 1;
end;

function ULuaParty_SupportsSpeedChanges(L: Plua_State): Integer; cdecl;
begin
  lua_pushboolean(L, true);
  Result := 1;
end;

function ULuaParty_SupportsPassMedley(L: Plua_State): Integer; cdecl;
begin
  lua_pushboolean(L, true);
  Result := 1;
end;

function ULuaParty_SetRoundUnavailable(L: Plua_State): Integer; cdecl;
var
  Owner: TLuaPlugin;
  Reason: UTF8String;
begin
  Reason := luaL_checkstring(L, 1);
  Owner := Lua_GetOwner(L);
  lua_pushboolean(L, Assigned(Owner) and Party.SetRoundUnavailable(Owner.Id, Reason));
  Result := 1;
end;

{ Party.Register - register party mode at party manager
  arguments: info: table
                   Name: String;          //< Name used as identifier (language strings, etc.). Has to be set.
                   CanNonParty: Boolean   //< mode is playable when not in party mode. defaulted to false if not set
                   CanParty: Boolean      //< mode is playable in party mode. defaulted to false if not set
                   PlayerCount: Table     //< playable with one, two, three etc. players per team. defaulted to no restrictions if not set. (use table constructor e.g. {1, 2, 3) means playable w/ 1, 2 or three players)
                   TeamCount: Table       //< playable with one, two, three etc. different teams. defaulted to no restrictions if not set. (use table constructor e.g. {1, 2, 3) means playable w/ 1, 2 or three players)

                   BeforeSongSelect: String   //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)
                   AfterSongSelect: String    //< name of global that will be called after song is selected (if nil, not callable or returns true, default action will be executed)

                   BeforeSing: String         //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)
                   OnSing: String             //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)
                   OnLine: String             //< optional per-finalized-line checkpoint callback
                   RawHighscores: Boolean     //< allow eligible solo singer scores for line modes
                   AfterSing: String          //< name of global that will be called before song select screen is shown (if nil, not callable or returns true, default action will be executed)}
function ReadSingingPreset(L: Plua_State; var Mode: TParty_ModeInfo): boolean;
var Key: string; Target: lua_Number;
begin
  Result := false;
  if not lua_isTable(L, -1) then Exit;
  lua_pushnil(L);
  while lua_next(L, -2) <> 0 do
  begin
    if lua_type(L, -2) <> LUA_TSTRING then Exit;
    Key := lua_tostring(L, -2);
    if (Key = 'target') and (lua_type(L, -1) = LUA_TNUMBER) then
    begin
      Target := lua_tonumber(L, -1);
      if not ((Target >= 1) and (Target <= 10000)) then Exit;
      if Trunc(Target) <> Target then Exit;
      Mode.DefaultTarget := Trunc(Target);
    end
    else if (Key = 'hideLyrics') and lua_isboolean(L, -1) then
    begin
      if lua_toboolean(L, -1) then Mode.DefaultCues := Mode.DefaultCues or 1;
    end
    else if (Key = 'hideNotes') and lua_isboolean(L, -1) then
    begin
      if lua_toboolean(L, -1) then Mode.DefaultCues := Mode.DefaultCues or 2;
    end
    else if (Key = 'ranking') and (lua_type(L, -1) = LUA_TSTRING) and
            (lua_tostring(L, -1) = 'threshold') then Mode.ThresholdRanking := true
    else Exit;
    lua_pop(L, 1);
  end;
  Result := not Mode.ThresholdRanking or (Mode.DefaultTarget > 0);
end;

function ULuaParty_Register(L: Plua_State): Integer; cdecl;
  var
    Info: TParty_ModeInfo;
    Key: String;
    P: TLuaPlugin;
begin
  Result := 0;
  
  // check for table on stack
  luaL_checkType(L, 1, LUA_TTABLE);

  // get parent id
  P := Lua_GetOwner(L);


  // set mode info to default
  Party.DefaultModeInfo(Info);


  // set parent in info rec and pop it from stack
  Info.Parent := P.Id;

  // go through table elements
  lua_pushNil(L);
  while (lua_Next(L, 1) <> 0) do
  begin
    Key := lowercase(lua_ToString(L, -2));

    if (Key = 'name') and lua_isString(L, -1) then
      Info.Name := lua_toString(L, -1)
    else if (Key = 'cannonparty') and lua_isBoolean(L, -1) then
      Info.CanNonParty := lua_toBoolean(L, -1)
    else if (Key = 'canparty') and lua_isBoolean(L, -1) then
      Info.CanParty := lua_toBoolean(L, -1)
    else if Key = 'singingrules' then
    begin
      if not ReadSingingPreset(L, Info) then Exit(luaL_error(L, 'Invalid singing rule preset'));
    end
    else if (Key = 'rawhighscores') and lua_isBoolean(L, -1) then
      Info.RawHighscores := lua_toBoolean(L, -1)
    else if (Key = 'sessionoption') and lua_isString(L, -1) then
      Info.SessionOption := lua_tostring(L, -1)
    else if (Key = 'privatequiz') and lua_isBoolean(L, -1) then
      Info.PrivateQuiz := lua_toboolean(L, -1)
    else if (Key = 'quizstart') and lua_isString(L, -1) then
      Info.Functions.QuizStart := lua_tostring(L, -1)
    else if (Key = 'quizguess') and lua_isString(L, -1) then
      Info.Functions.QuizGuess := lua_tostring(L, -1)
    else if (Key = 'quizscores') and lua_isString(L, -1) then
      Info.Functions.QuizScores := lua_tostring(L, -1)
    else if (Key = 'quizphase') and lua_isString(L, -1) then
      Info.Functions.QuizPhase := lua_tostring(L, -1)
    else if (Key = 'playercount') and lua_isTable(L, -1) then
      Info.PlayerCount := lua_toBinInt(L, -1)
    else if (Key = 'teamcount') and lua_isTable(L, -1) then
      Info.TeamCount := lua_toBinInt(L, -1)
    else if Key = 'options' then
    begin
      if not ReadModeOptions(L, Info.Options) then
        Exit(luaL_error(L, 'Invalid party mode options'));
    end
    else if (Key = 'beforesongselect') and lua_isString(L, -1) then
      Info.Functions.BeforeSongSelect := lua_toString(L, -1)
    else if (Key = 'aftersongselect') and lua_isString(L, -1) then
      Info.Functions.AfterSongSelect := lua_toString(L, -1)
    else if (Key = 'songloaded') and lua_isString(L, -1) then
      Info.Functions.SongLoaded := lua_toString(L, -1)
    else if (Key = 'prepareround') and lua_isString(L, -1) then
      Info.Functions.PrepareRound := lua_toString(L, -1)
    else if (Key = 'beforesing') and lua_isString(L, -1) then
      Info.Functions.BeforeSing := lua_toString(L, -1)
    else if (Key = 'onsing') and lua_isString(L, -1) then
      Info.Functions.OnSing := lua_toString(L, -1)
    else if (Key = 'online') and lua_isString(L, -1) then
      Info.Functions.OnLine := lua_toString(L, -1)
    else if (Key = 'aftersing') and lua_isString(L, -1) then
      Info.Functions.AfterSing := lua_toString(L, -1);

    // pop value from stack so key is on top
    lua_pop(L, 1);
  end;

  // clear stack from table
  lua_pop(L, lua_gettop(L));

  if Info.PrivateQuiz and ((not Info.CanParty) or Info.CanNonParty or
     (Info.Functions.QuizStart = '') or (Info.Functions.QuizGuess = '') or
     (Info.Functions.QuizScores = '') or (Info.Functions.QuizPhase = '')) then
    Exit(luaL_error(L, 'Incomplete private Party quiz registration'));

  if not Party.RegisterMode(Info) then
    luaL_error(L, PChar('can''t register party mode at party manager in Party.Register. Is Info.Name defined or is there another mode with this name?'));
end;

{ Party.GameFinished - returns true if no party game is running or all rounds
  of current game were played }
function ULuaParty_GameFinished(L: Plua_State): Integer; cdecl;
begin
  // clear stack
  lua_pop(L, lua_gettop(L));

  // push result
  lua_pushBoolean(L, Party.GameFinished);

  //we return one value
  Result := 1;
end;

{ Party.SetRoundRanking - sets ranking of current party round,
  if no party game is started or party game is finished
  it will raise an error }
function ULuaParty_SetRoundRanking(L: Plua_State): Integer; cdecl;
var
  R: AParty_TeamRanking;
  I: Integer;
  Rank: Integer;
begin
  Result := 0;

  luaL_checktype(L, 1, LUA_TTABLE);

  lua_checkstack(L, 1);

  SetLength(R, Length(Party.Teams));

  for I := 0 to High(R) do
  begin
    lua_pushInteger(L, (I+1));
    lua_gettable(L, 1);

    R[I].Rank := Length(R);
    R[I].Team := I;
    if (lua_isnumber(L, -1)) then
    begin
      Rank := lua_toInteger(L, -1);
      if (Rank >= 1) and (Rank <= Length(R)) then
        R[I].Rank := Rank
    end;

    lua_pop(L, 1);
    
  end;

  // pop table
  lua_pop(L, 1);

  if (not Party.SetRanking(R)) then
    luaL_error(L, PChar('cann''t set party round ranking. Is party started and not finished yet?'));
end;

{ Party.GetTeams - returns a table with all information and structure as
  in the TPartyGame.Teams array }
function ULuaParty_GetTeams(L: Plua_State): Integer; cdecl;
  var
    Team: Integer;
    Player: Integer;
begin
  // clear stack
  lua_pop(L, lua_gettop(L));

  // ensure we have enough stack slots left
  lua_checkstack(L, 7);

  // create the table we want to return
  lua_createtable(L, Length(Party.Teams), 0);

  // add the teams
  for Team := 0 to High(Party.Teams) do
  begin
    // push key for current teams value. lua array beggins at 1
    lua_pushInteger(L, Team + 1);

    // push table containing team info and players table
    lua_createtable(L, 0, 5);

    // team name
    lua_pushString(L, PChar(Party.Teams[Team].Name));
    lua_setField(L, -2, 'Name');

    // team score
    lua_pushInteger(L, Party.Teams[Team].Score);
    lua_setField(L, -2, 'Score');

    // team jokers left
    lua_pushInteger(L, Party.Teams[Team].JokersLeft);
    lua_setField(L, -2, 'JokersLeft');

    // team nextPlayer
    lua_pushInteger(L, Party.Teams[Team].NextPlayer);
    lua_setField(L, -2, 'NextPlayer');

    // team players table
    lua_createtable(L, Length(Party.Teams[Team].Players), 0);

    //add players
    for Player := 0 to High(Party.Teams[Team].Players) do
    begin
      // push key for current players value. lua array beggins at 1
      lua_pushInteger(L, Player + 1);

      // push table containing player info
      lua_createTable(L, 0, 2);

      // player name
      lua_PushString(L, PChar(Party.Teams[Team].Players[Player].Name));
      lua_SetField(L, -2, 'Name');

      // players times played
      lua_PushInteger(L, Party.Teams[Team].Players[Player].TimesPlayed);
      lua_SetField(L, -2, 'TimesPlayed');

      // add value - key - pair to teams player table
      lua_setTable(L, -3);
    end;

    lua_setField(L, -2, 'Players');

    // add value - key - pair to returned table
    lua_setTable(L, -3);
  end;

  // we return 1 value (the first table)
  Result := 1;
end;

{ Party.SetTeams - changes all fields from TPartyGame.Teams that have been
  set in the table given as first argument. Returns false if playback has
  already locked a requested current player change.}
function ULuaParty_SetTeams(L: Plua_State): Integer; cdecl;

var
  CurrentPlayerChangeRejected: boolean;

  procedure Do_Player(Team, Player: Integer);
    var
      Key: String;
  begin
    if (Player >= 0) and (Player <= High(Party.Teams[Team].Players)) then
    begin
      // go through table elements
      lua_pushNil(L);
      while (lua_Next(L, -2) <> 0) do
      begin
        Key := lowercase(lua_ToString(L, -2));

        if (Key = 'name') and lua_isString(L, -1) then
          Party.Teams[Team].Players[Player].Name := lua_toString(L, -1)
        else if (Key = 'timesplayed') and lua_isNumber(L, -1) then
          Party.Teams[Team].Players[Player].TimesPlayed := lua_toInteger(L, -1);

        // pop value from stack so key is on top
        lua_pop(L, 1);
      end;
    end;
  end;

  procedure Do_Players(Team: Integer);
  begin
    // go through table elements
    lua_pushNil(L);
    while (lua_Next(L, -2) <> 0) do
    begin
      // check if key is a number and value is a table
      if (lua_isNumber(L, -2)) and (lua_isTable(L, -1)) then
        Do_Player(Team, lua_toInteger(L, -2));

      // pop value from stack so key is on top
      lua_pop(L, 1);
    end;
  end;

  procedure Do_Team(Team: Integer);
    var
      Key: String;
  begin
    if (Team >= 0) and (Team <= High(Party.Teams)) then
    begin
      // go through table elements
      lua_pushNil(L);
      while (lua_Next(L, -2) <> 0) do
      begin
        Key := lowercase(lua_ToString(L, -2));

        if (Key = 'name') and lua_isString(L, -1) then
          Party.Teams[Team].Name := lua_toString(L, -1)
        else if (Key = 'score') and lua_isNumber(L, -1) then
          Party.Teams[Team].Score := lua_toInteger(L, -1)
        else if (Key = 'jokersleft') and lua_isNumber(L, -1) then
          Party.Teams[Team].JokersLeft := lua_toInteger(L, -1)
        else if (Key = 'currentplayer') and lua_isNumber(L, -1) then
        begin
          if Party.RoundRosterLocked then CurrentPlayerChangeRejected := true
          else Party.Teams[Team].NextPlayer := lua_toInteger(L, -1);
        end
        else if (Key = 'players') and lua_isTable(L, -1) then
          Do_Players(Team);

        // pop value from stack so key is on top
        lua_pop(L, 1);
      end;
    end;
  end;
begin
  CurrentPlayerChangeRejected := false;

  // check for table on stack
  luaL_checkType(L, 1, LUA_TTABLE);


  // go through table elements
  lua_pushNil(L);
  while (lua_Next(L, 1) <> 0) do
  begin
    // check if key is a number and value is a table
    if (lua_isNumber(L, -2)) and (lua_isTable(L, -1)) then
      Do_Team(lua_toInteger(L, -2));

    // pop value from stack so key is on top
    lua_pop(L, 1);
  end;

  Party.RefreshRoundRoster;
  lua_pushboolean(L, not CurrentPlayerChangeRejected);
  Result := 1;
end;

end.
