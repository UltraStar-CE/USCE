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

unit ULuaUsdx;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses ULua;

{ some basic lua c functions from usdx table }

{ Usdx.Time - returns sdl_time to have time numbers comparable with
              UltraStar Community Edition ones. no arguments }
function ULuaUsdx_Time(L: Plua_State): Integer; cdecl;

{ Usdx.Version - returns Usdx version string (the same that US_Version
  language-constant does). no arguments }
function ULuaUsdx_Version(L: Plua_State): Integer; cdecl;

{ Usdx.Translate - returns the current language's text for a translation key }
function ULuaUsdx_Translate(L: Plua_State): Integer; cdecl;

{ Uses the same transliteration as song library search. }
function ULuaUsdx_Transliterate(L: Plua_State): Integer; cdecl;

{ Usdx.LoadPluginModule - executes a sibling Lua file by stem and returns its value,
  or nil and an error. Resolves relative to the owning plugin's file. }
function ULuaUsdx_LoadPluginModule(L: Plua_State): Integer; cdecl;
{ Usdx.Hook - returns an hook table with name and Unhook function
              arguments: event_name: string }
function ULuaUsdx_Hook(L: Plua_State): Integer; cdecl;

{ Usdx.ShutMeDown - no results, no arguments
  unloads the calling plugin }
function ULuaUsdx_ShutMeDown(L: Plua_State): Integer; cdecl;

const
  ULuaUsdx_Lib_f: array [0..7] of lual_reg = (
    (name:'Version'; func:ULuaUsdx_Version),
    (name:'Time'; func:ULuaUsdx_Time),
    (name:'Hook'; func:ULuaUsdx_Hook),
    (name:'ShutMeDown'; func:ULuaUsdx_ShutMeDown),
    (name:'Translate'; func:ULuaUsdx_Translate),
    (name:'Transliterate'; func:ULuaUsdx_Transliterate),
    (name:'LoadPluginModule'; func:ULuaUsdx_LoadPluginModule),
    (name:nil;func:nil)
  );

implementation
uses sdl2, ULuaCore, ULuaUtils, UHookableEvent, UConfig, ULanguage, UUnicodeUtils;

function ULuaUsdx_Transliterate(L: Plua_State): Integer; cdecl;
var
  Value, Folded: UTF8String;
  Data: PChar;
  Size: size_t;
begin
  Data := luaL_checklstring(L, 1, @Size);
  SetString(Value, Data, Size);
  Folded := TransliterateToASCII(Value);
  lua_pushlstring(L, PChar(Folded), Length(Folded));
  Result := 1;
end;

function ULuaUsdx_LoadPluginModule(L: Plua_State): Integer; cdecl;
var
  Name, Source, ChunkName: System.RawByteString;
begin
  Name := luaL_checkstring(L, 1);
  if not Lua_GetOwner(L).ReadLocalModule(Name, Source, ChunkName) then
  begin
    lua_pushnil(L);
    lua_pushstring(L, PChar('Could not read sibling Lua module: ' + Name));
    Exit(2);
  end;
  if (luaL_loadbuffer(L, PChar(Source), Length(Source), PChar(ChunkName)) = 0) and
     (lua_pcall(L, 0, 1, 0) = 0) then Exit(1);
  lua_pushnil(L);
  lua_insert(L, -2);
  Result := 2;
end;

function ULuaUsdx_Translate(L: Plua_State): Integer; cdecl;
var
  Text: UTF8String;
begin
  Text := Language.Translate(luaL_checkstring(L, 1));
  lua_pushstring(L, PChar(Text));
  Result := 1;
end;

{ Usdx.Time - returns sdl_time to have time numbers comparable with
              UltraStar Community Edition ones. no arguments }
function ULuaUsdx_Time(L: Plua_State): Integer; cdecl;
  var top: Integer;
begin
  //remove arguments (if any)
  top := lua_gettop(L);

  if (top > 0) then
    lua_pop(L, top);

  //push result
  lua_pushinteger(L, SDL_GetTicks);
  Result := 1; //one result
end;

{ Usdx.Version - returns Usdx version string (the same that US_Version
  language-constant does). no arguments }
function ULuaUsdx_Version(L: Plua_State): Integer; cdecl;
  var top: Integer;
begin
  //remove arguments (if any)
  top := lua_gettop(L);

  if (top > 0) then
    lua_pop(L, top);

  //push result
  lua_pushstring(L, PChar(USCEVersionStr()));
  Result := 1; //one result
end;

{ Usdx.Hook - returns an hook table with name and Unhook function
              arguments: event_name: string; function_name: string }
function ULuaUsdx_Hook(L: Plua_State): Integer; cdecl;
var
  EventName: String;
  FunctionName: String;
  P: TLuaPlugin;
  Event: THookableEvent;
begin
  EventName := luaL_checkstring(L, 1);
  FunctionName := luaL_checkstring(L, 2);

  P := Lua_GetOwner(L);

  lua_pop(L, lua_gettop(L)); //clear stack

  Result := 1;

  Event := LuaCore.GetEventByName(EventName);
  if (Event <> nil) then
  begin
    Event.Hook(L, P.Id, FunctionName);
  end
  else
    luaL_error(L, PChar('event does not exist: ' + EventName));
end;

function ULuaUsdx_ShutMeDown(L: Plua_State): Integer; cdecl;
  var
    top: Integer;
    P: TLuaPlugin;
begin
  Result := 0;
  
  //remove arguments (if any)
  top := lua_gettop(L);

  if (top > 0) then
    lua_pop(L, top);

  P := Lua_GetOwner(L);

  P.ShutMeDown;
end;

end.
