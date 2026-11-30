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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/branches/experimental/Lua/src/lua/ULuaTexture.pas $
 * $Id: ULuaTexture.pas 1551 2009-01-04 14:08:33Z Hawkear $
 *}

unit ULuaScreenSing;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UIni,
  ULua;

{ returns a table with following structure:
    t[1..playercount] = score of player i }
function ULuaScreenSing_GetScores(L: Plua_State): Integer; cdecl;

{ returns a table with following structure:
    t[1..playercount] = rating of player i range: [0..1] }
function ULuaScreenSing_GetRating(L: Plua_State): Integer; cdecl;

{ returns a table with following structure:
    t[1..playercount] = rect of players score background: table(x, y, w, h) }
function ULuaScreenSing_GetScoreBGRect(L: Plua_State): Integer; cdecl;

{ returns a table with following structure:
    t[1..playercount] = rect of players rating bar: table(x, y, w, h) }
function ULuaScreenSing_GetRBRect(L: Plua_State): Integer; cdecl;

{ ScreenSing.GetBPM - no arguments
  returns the beats per minutes of the current song in quarts }
function ULuaScreenSing_GetBPM(L: Plua_State): Integer; cdecl;

{ ScreenSing.BeatsToSeconds(Beats: float)
  returns the time in seconds that the given number of beats (in quarts) last }
function ULuaScreenSing_BeatsToSeconds(L: Plua_State): Integer; cdecl;

{ ScreenSing.SecondsToBeats(Seconds: float)
  returns the Beats in quarts that the given seconds last }
function ULuaScreenSing_SecondsToBeats(L: Plua_State): Integer; cdecl;

{ ScreenSing.GetBeat() - returns current beat of lyricstate (in quarts) }
function ULuaScreenSing_GetBeat(L: Plua_State): Integer; cdecl;

{ finishes current song, if sing screen is not shown it will raise
  an error }
function ULuaScreenSing_Finish(L: Plua_State): Integer; cdecl;

{ ScreenSing.GetSettings - no arguments
  returns a table filled with the data of TScreenSing.Settings }
function ULuaScreenSing_GetSettings(L: Plua_State): Integer; cdecl;

{ ScreenSing.SetSettings - arguments: Table
  sets all attributes of TScreenSing.Settings that are
  unequal to nil in Table }
function ULuaScreenSing_SetSettings(L: Plua_State): Integer; cdecl;

{ ScreenSing.GetSongLines - no arguments
  returns a table filled with lines of the loaded song or
  nil if no song is loaded (singscreen is not displayed)
  structure of returned table:
    array [1.."count of lines"]
     \
     | Start, End: integer - first beat and exclusive end beat
     | StartSeconds, EndSeconds: number - same positions on the song clock
     | Scored: boolean - the line contains notes worth points
     | Lyric: string  - full lyric of the line
     | Notes: array [1.."count notes of this line"]
     \
      | Start: integer    - beat the note starts at
      | Length: integer   - length in beats
      | Tone: integer     - pitch that has to be sung, full range
      | NoteType: integer - 0 freestyle, 1 normal, 2 golden, 3 rap, 4 golden rap
      | Text: string      - text of this fragment }
function ULuaScreenSing_GetSongLines(L: Plua_State): Integer; cdecl;
function ULuaScreenSing_GetSingerSongLines(L: Plua_State): Integer; cdecl;
function ULuaScreenSing_GetPerformanceComplete(L: Plua_State): integer; cdecl;
function ULuaScreenSing_SetScoreRows(L: Plua_State): integer; cdecl;
function ULuaScreenSing_SetPerformanceEffects(L: Plua_State): integer; cdecl;
function ULuaScreenSing_HasInstrumentalTrack(L: Plua_State): integer; cdecl;
function ULuaScreenSing_GetPerformancePosition(L: Plua_State): integer; cdecl;
function ULuaScreenSing_GetPassMicTiming(L: Plua_State): integer; cdecl;
function ULuaScreenSing_ShowMessage(L: Plua_State): integer; cdecl;
function ULuaScreenSing_SetHiddenLyricLines(L: Plua_State): integer; cdecl;
function ULuaScreenSing_SetAudienceCue(L: Plua_State): integer; cdecl;
function ULuaScreenSing_SupportsScoredChoir(L: Plua_State): integer; cdecl;
function ULuaScreenSing_GetChoirPhones(L: Plua_State): integer; cdecl;
function ULuaScreenSing_ReadChoirWindow(L: Plua_State): integer; cdecl;
function ULuaScreenSing_GetLiveRatings(L: Plua_State): integer; cdecl;
function ULuaScreenSing_GetScoredChartRange(L: Plua_State): integer; cdecl;

const
  ULuaScreenSing_Lib_f: array [0..26] of lual_reg = (
    (name:'GetScores';func:ULuaScreenSing_GetScores),
    (name:'SetScoreRows';func:ULuaScreenSing_SetScoreRows),
    (name:'GetRating';func:ULuaScreenSing_GetRating),
    (name:'GetBPM';func:ULuaScreenSing_GetBPM),
    (name:'BeatsToSeconds';func:ULuaScreenSing_BeatsToSeconds),
    (name:'SecondsToBeats';func:ULuaScreenSing_SecondsToBeats),
    (name:'GetBeat';func:ULuaScreenSing_GetBeat),
    (name:'GetScoreBGRect';func:ULuaScreenSing_GetScoreBGRect),
    (name:'GetRBRect';func:ULuaScreenSing_GetRBRect),
    (name:'Finish';func:ULuaScreenSing_Finish),
    (name:'GetSettings';func:ULuaScreenSing_GetSettings),
    (name:'SetSettings';func:ULuaScreenSing_SetSettings),
    (name:'GetSongLines';func:ULuaScreenSing_GetSongLines),
    (name:'GetSingerSongLines';func:ULuaScreenSing_GetSingerSongLines),
    (name:'GetPerformanceComplete';func:ULuaScreenSing_GetPerformanceComplete),
    (name:'SetPerformanceEffects';func:ULuaScreenSing_SetPerformanceEffects),
    (name:'HasInstrumentalTrack';func:ULuaScreenSing_HasInstrumentalTrack),
    (name:'GetPerformancePosition';func:ULuaScreenSing_GetPerformancePosition),
    (name:'GetPassMicTiming';func:ULuaScreenSing_GetPassMicTiming),
    (name:'ShowMessage';func:ULuaScreenSing_ShowMessage),
    (name:'SetHiddenLyricLines';func:ULuaScreenSing_SetHiddenLyricLines),
    (name:'SetAudienceCue';func:ULuaScreenSing_SetAudienceCue),
    (name:'SupportsScoredChoir';func:ULuaScreenSing_SupportsScoredChoir),
    (name:'GetChoirPhones';func:ULuaScreenSing_GetChoirPhones),
    (name:'ReadChoirWindow';func:ULuaScreenSing_ReadChoirWindow),
    (name:'GetLiveRatings';func:ULuaScreenSing_GetLiveRatings),
    (name:'GetScoredChartRange';func:ULuaScreenSing_GetScoredChartRange)
  );

implementation
uses
  math,
  UScreenSingController,
  UPartyMicHandoff,
  UAudioCalibrationSessions,
  UNote,
  USong,
  UDisplay,
  UGraphic,
  UMusic,
  ULyrics,
  ULuaUtils,
  ULuaCore,
  UParty,
  URecord,
  UScreenSong,
  USingScores,
  SysUtils;

var ChoirAnalysis: TCaptureBuffer;

function ULuaScreenSing_SupportsScoredChoir(L: Plua_State): integer; cdecl;
begin
  lua_pushboolean(L, PartyScoredChoirSupported);
  Result := 1;
end;

function ULuaScreenSing_GetChoirPhones(L: Plua_State): integer; cdecl;
var
  Phones: TPartyChoirPhones;
  I: integer;
begin
  Phones := nil;
  if Assigned(Party) and Assigned(Lua_GetOwner(L)) then
    Phones := Party.FreezeChoirRoster(Lua_GetOwner(L).Id);
  lua_createtable(L, Length(Phones), 0);
  for I := 0 to High(Phones) do
  begin
    lua_pushinteger(L, I + 1);
    lua_createtable(L, 0, 3);
    lua_pushstring(L, PChar(Phones[I].Id));
    lua_setfield(L, -2, 'id');
    lua_pushinteger(L, Phones[I].Team);
    lua_setfield(L, -2, 'team');
    lua_pushinteger(L, Phones[I].Slot);
    lua_setfield(L, -2, 'slot');
    lua_settable(L, -3);
  end;
  Result := 1;
end;

function ULuaScreenSing_ReadChoirWindow(L: Plua_State): integer; cdecl;
var
  Phone: TPartyChoirPhone;
  Id: UTF8String;
  Slot, Rms, Pitch, CaptureTrimMs: integer;
  Offset: double;
begin
  Result := 0;
  if not PartyScoredChoirSupported or not Assigned(ScreenSing) or not ScreenSing.ShowFinish or ScreenSing.Paused or
     not Assigned(Display.CurrentScreen) or (Display.CurrentScreen^ <> ScreenSing) or
     (lua_type(L, 1) <> LUA_TSTRING) or (lua_type(L, 2) <> LUA_TNUMBER) or
     (lua_type(L, 3) <> LUA_TNUMBER) then Exit;
  Id := lua_tostring(L, 1);
  Slot := lua_tointeger(L, 2);
  Offset := LyricsState.Tempo.ToPlayback(lua_tonumber(L, 3)) - LyricsState.Tempo.ToPlayback(LyricsState.FrameTime);
  if not ((Offset >= -1) and (Offset <= 0)) or (Slot < 1) or (Slot > 12) then Exit;
  CaptureTrimMs := ConfiguredPhoneCaptureOffsetMs(Slot - 1);
  if CaptureTrimMs <> UnavailablePhoneCaptureOffset then Offset := Offset + CaptureTrimMs / 1000;
  if Offset > 0 then Exit;
  if not Assigned(Party) or not Assigned(Lua_GetOwner(L)) or not Party.OwnsCurrentRound(Lua_GetOwner(L).Id) then Exit;
  for Phone in Party.ChoirPhones(false) do
    if (Phone.Id = Id) and (Phone.Slot = Slot) then
    begin
      if not Assigned(ChoirAnalysis) then ChoirAnalysis := TCaptureBuffer.Create;
      if not ChoirAnalysis.AnalyzeOwnedChoirWindow(Slot - 1, Id,
        LyricsState.FrameHostUs + Round(Offset * 1000000), Rms, Pitch) then Exit;
      lua_pushinteger(L, Rms);
      lua_pushinteger(L, Pitch);
      Exit(2);
    end;
end;

{ SetScoreRows(nil) restores individual live scores. Rows use one-based singer slots.
  Optional contributions list each result label, points, and optional raw score. }
function ULuaScreenSing_SetScoreRows(L: Plua_State): integer; cdecl;
const
  MaxCaptionBytes = 1024;
var
  Rows: TPartyScoreRows;
  UsedSingers: TPartyScoreMembers;
  Count, MemberCount, I, J, Singer, Color, ActiveSingers: integer;

  function ReadInteger(Minimum, Maximum: integer; out Value: integer): boolean;
  var
    Number: lua_Number;
  begin
    Result := false;
    if lua_type(L, -1) <> LUA_TNUMBER then Exit;
    Number := lua_tonumber(L, -1);
    if not ((Number >= Minimum) and (Number <= Maximum)) then Exit;
    if Number <> Trunc(Number) then Exit;
    Value := Trunc(Number);
    Result := true;
  end;

  function ReadField(const Name: PChar; Minimum, Maximum: integer; out Value: integer): boolean;
  begin
    lua_getfield(L, -1, Name);
    Result := ReadInteger(Minimum, Maximum, Value);
    lua_pop(L, 1);
  end;

  function ReadLabel(out LabelText: UTF8String): boolean;
  var
    LabelLength: SizeUInt;
  begin
    lua_getfield(L, -1, 'label');
    LabelLength := lua_objlen(L, -1);
    Result := (lua_type(L, -1) = LUA_TSTRING) and
      (LabelLength > 0) and (LabelLength <= MaxCaptionBytes);
    if Result then
    begin
      SetString(LabelText, lua_tostring(L, -1), LabelLength);
      Result := Pos(#0, LabelText) = 0;
    end;
    lua_pop(L, 1);
  end;

  function ReadContributions(out Contributions: TPartyScoreContributions): boolean;
  var
    Index, LengthOfList: integer;
  begin
    lua_getfield(L, -1, 'contributions');
    if not lua_isnil(L, -1) then
    begin
      if not lua_istable(L, -1) or (lua_objlen(L, -1) > High(integer)) then Exit(false);
      LengthOfList := lua_objlen(L, -1);
      SetLength(Contributions, LengthOfList);
      for Index := 0 to LengthOfList - 1 do
      begin
        lua_rawgeti(L, -1, Index + 1);
        if not lua_istable(L, -1) then Exit(false);
        with Contributions[Index] do
        begin
          if not ReadLabel(LabelText) or not ReadField('points', Low(integer), High(integer), Points) then Exit(false);
          lua_getfield(L, -1, 'raw');
          HasRaw := not lua_isnil(L, -1);
          if HasRaw and not ReadInteger(0, High(integer), Raw) then Exit(false);
          lua_pop(L, 1);
        end;
        lua_pop(L, 1);
      end;
    end;
    lua_pop(L, 1);
    Result := true;
  end;

begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(ScreenSing.Scores) then Exit;
  if lua_isnil(L, 1) then
  begin
    ScreenSing.Scores.SetPartyRows(nil);
    Exit;
  end;
  ActiveSingers := Min(PlayersPlay, ScreenSing.Scores.PlayerCount);
  if not lua_istable(L, 1) or (lua_objlen(L, 1) > ActiveSingers) then Exit;
  Count := lua_objlen(L, 1);
  SetLength(Rows, Count);
  UsedSingers := [];
  for I := 0 to Count - 1 do
  begin
    lua_rawgeti(L, 1, I + 1);
    if not lua_istable(L, -1) then Exit;
    if not ReadField('maximum', 1, High(integer), Rows[I].Maximum) or
       not ReadField('value', 0, Rows[I].Maximum, Rows[I].Value) then Exit;
    lua_getfield(L, -1, 'choirBonus');
    Rows[I].HasChoirBonus := not lua_isnil(L, -1);
    if Rows[I].HasChoirBonus and (not PartyScoredChoirSupported or
       not ReadInteger(0, Rows[I].Value, Rows[I].ChoirBonus)) then Exit;
    lua_pop(L, 1);
    lua_getfield(L, -1, 'color');
    Rows[I].HasColor := not lua_isnil(L, -1);
    if Rows[I].HasColor then
    begin
      if not ReadInteger(0, $FFFFFF, Color) then Exit;
      Rows[I].Color := Color;
    end;
    lua_pop(L, 1);
    if not ReadLabel(Rows[I].Caption) or not ReadContributions(Rows[I].Contributions) then Exit;
    lua_getfield(L, -1, 'members');
    if not lua_istable(L, -1) or (lua_objlen(L, -1) > ActiveSingers) then Exit;
    MemberCount := lua_objlen(L, -1);
    if MemberCount = 0 then Exit;
    for J := 1 to MemberCount do
    begin
      lua_rawgeti(L, -1, J);
      if not ReadInteger(1, ActiveSingers, Singer) then Exit;
      Dec(Singer);
      if Singer in UsedSingers then Exit;
      Include(UsedSingers, Singer);
      Include(Rows[I].Members, Singer);
      lua_pop(L, 1);
    end;
    lua_pop(L, 2);
  end;
  ScreenSing.Scores.SetPartyRows(Rows);
end;

function ULuaScreenSing_GetPerformanceComplete(L: Plua_State): integer; cdecl;
begin
  lua_pushboolean(L, Assigned(ScreenSing) and ScreenSing.PerformanceComplete);
  Result := 1;
end;

{ Effects apply only to the active performance. Nil or absent fields clear them. }
function ULuaScreenSing_SetPerformanceEffects(L: Plua_State): integer; cdecl;
var
  HideLyrics, HideNotes, MuteMusic, MuteVocals: boolean;

  function ReadEffect(const FieldName: PChar; out Enabled: boolean): boolean;
  begin
    lua_getfield(L, 1, FieldName);
    Result := lua_isnil(L, -1) or lua_isboolean(L, -1);
    Enabled := lua_isboolean(L, -1) and lua_toboolean(L, -1);
    lua_pop(L, 1);
  end;

begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(Display.CurrentScreen) or
     (Display.CurrentScreen^ <> ScreenSing) or not ScreenSing.ShowFinish then Exit;
  if lua_isnil(L, 1) then
    ScreenSing.SetPerformanceEffects(false, false, false, false)
  else if lua_istable(L, 1) and ReadEffect('hideLyrics', HideLyrics) and
    ReadEffect('hideNotes', HideNotes) and ReadEffect('muteMusic', MuteMusic) and
    ReadEffect('muteVocals', MuteVocals) then
    ScreenSing.SetPerformanceEffects(HideLyrics, HideNotes, MuteMusic, MuteVocals);
end;

function ULuaScreenSing_HasInstrumentalTrack(L: Plua_State): integer; cdecl;
begin
  lua_pushboolean(L, Assigned(AudioPlayback) and AudioPlayback.HasInstrumentalTrack);
  Result := 1;
end;

{ Beat, playback and song revisions, chart time, playable start and end in seconds. }
function ULuaScreenSing_GetPerformancePosition(L: Plua_State): integer; cdecl;
begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(CurrentSong) then Exit;
  lua_pushnumber(L, LyricsState.MidBeat);
  lua_pushinteger(L, ScreenSing.PlaybackRevision);
  lua_pushinteger(L, ScreenSing.SongRevision);
  lua_pushnumber(L, LyricsState.FrameTime);
  lua_pushnumber(L, CurrentSong.Start);
  lua_pushnumber(L, LyricsState.TotalTime);
  Result := 6;
  if (ScreenSong.Mode = smMedley) and Party.bPartyGame then
  begin
    lua_pushinteger(L, PlaylistMedley.CurrentMedleySong);
    lua_pushinteger(L, PlaylistMedley.NumMedleySongs);
    Result := 8;
  end;
end;

{ The current handoff turn and an optional warning in song seconds. }
function ULuaScreenSing_GetPassMicTiming(L: Plua_State): integer; cdecl;
var
  Owner: TLuaPlugin;
  State: TPartyHandoffState;
begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(CurrentSong) then Exit;
  Owner := Lua_GetOwner(L);
  if not Assigned(Party) or not Assigned(Owner) or not Party.OwnsCurrentRound(Owner.Id) or
     not Party.IsPassMicRound then Exit;
  State := ScreenSing.PassMicTiming(LyricsState.FrameTime);
  lua_pushinteger(L, State.Turn);
  Result := 1;
  if State.WarningDuration <= 0 then Exit;
  lua_pushnumber(L, State.WarningEnd);
  lua_pushnumber(L, State.WarningDuration);
  Result := 3;
end;

{ The current Party mode can show or clear its themed performance message.
  A warning may have an end time and duration in song seconds. }
function ULuaScreenSing_ShowMessage(L: Plua_State): integer; cdecl;
var
  Owner: TLuaPlugin;
  Caption: UTF8String;
  WarningEnd, WarningDuration: double;
begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(Display.CurrentScreen) or
     (Display.CurrentScreen^ <> ScreenSing) or not ScreenSing.ShowFinish then Exit;
  Owner := Lua_GetOwner(L);
  if not Assigned(Party) or not Assigned(Owner) or not Party.OwnsCurrentRound(Owner.Id) then Exit;
  if lua_isnoneornil(L, 1) then
    ScreenSing.SetPerformanceMessage('')
  else if (lua_type(L, 1) = LUA_TSTRING) and (lua_objlen(L, 1) <= 192) then
  begin
    SetString(Caption, lua_tostring(L, 1), lua_objlen(L, 1));
    if Pos(#0, Caption) <> 0 then Exit;
    WarningEnd := 0;
    WarningDuration := 0;
    if (lua_type(L, 2) = LUA_TNUMBER) and (lua_type(L, 3) = LUA_TNUMBER) then
    begin
      WarningEnd := lua_tonumber(L, 2);
      WarningDuration := lua_tonumber(L, 3);
    end;
    ScreenSing.SetPerformanceMessage(Caption, WarningEnd, WarningDuration);
  end;
end;

function ULuaScreenSing_SetAudienceCue(L: Plua_State): integer; cdecl;
var
  Phase, Caption: UTF8String;
  Team: integer;
  TeamNumber: lua_Number;
begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(Party) or not Assigned(Lua_GetOwner(L)) then Exit;
  if not Party.OwnsCurrentRound(Lua_GetOwner(L).Id) then Exit;
  if lua_isnoneornil(L, 1) then Phase := 'clear'
  else
  begin
    if (lua_type(L, 1) <> LUA_TSTRING) or (lua_type(L, 2) <> LUA_TSTRING) then Exit;
    Phase := lua_tostring(L, 1);
    Caption := lua_tostring(L, 2);
    if ((Phase <> 'ready') and (Phase <> 'sing')) or (Length(Caption) > 240) then Exit;
  end;
  Team := 0;
  if not lua_isnoneornil(L, 3) then
  begin
    if lua_type(L, 3) <> LUA_TNUMBER then Exit;
    TeamNumber := lua_tonumber(L, 3);
    if not ((TeamNumber >= 1) and (TeamNumber <= Length(Party.RoundTeams))) then Exit;
    Team := Trunc(TeamNumber);
    if Team <> TeamNumber then Exit;
  end;
  ScreenSing.SendAudienceCue(Phase, Caption, Team);
end;

function ULuaScreenSing_GetLiveRatings(L: Plua_State): integer; cdecl;
var
  I: integer;
  Evaluated: boolean;
  Rating: real;
begin
  lua_createtable(L, Length(Player), 0);
  for I := 0 to High(Player) do
  begin
    Evaluated := Player[I].DetectionReady and (Player[I].EvaluatedNotePotential > 0);
    Rating := 0;
    if Evaluated then
    begin
      Rating := EnsureRange((Player[I].Score + Player[I].ScoreGolden) /
        Player[I].EvaluatedNotePotential, 0, 1);
      // Numerator and denominator may accumulate the same points in different chunks.
      if Rating > 1 - 1e-10 then Rating := 1;
    end;
    lua_pushinteger(L, I + 1);
    lua_createtable(L, 0, 3);
    lua_pushnumber(L, Rating);
    lua_setfield(L, -2, 'rating');
    lua_pushboolean(L, Evaluated);
    lua_setfield(L, -2, 'evaluated');
    lua_pushinteger(L, Player[I].DetectionBeat);
    lua_setfield(L, -2, 'beat');
    lua_settable(L, -3);
  end;
  Result := 1;
end;

function ULuaScreenSing_GetScoredChartRange(L: Plua_State): integer; cdecl;
var
  LineIndex, NoteIndex, FirstBeat: integer;
  Note: PLineFragment;
begin
  Result := 0;
  if not Assigned(CurrentSong) or (Length(CurrentSong.Tracks) = 0) then Exit;
  FirstBeat := High(integer);
  with CurrentSong.Tracks[0] do
  begin
    for LineIndex := 0 to High do
      for NoteIndex := 0 to Lines[LineIndex].HighNote do
      begin
        Note := @Lines[LineIndex].Notes[NoteIndex];
        if not Note.ScoreExcluded and (Note.Duration > 0) and
           (ScoreFactor[Note.NoteType] > 0) then
          FirstBeat := Min(FirstBeat, Note.StartBeat);
      end;
    if FirstBeat >= HighestScoredBeat then Exit;
    lua_pushinteger(L, FirstBeat);
    lua_pushinteger(L, HighestScoredBeat);
  end;
  Result := 2;
end;

{ Chart indices from track 1, one-based, including the upcoming lyric preview. }
function ULuaScreenSing_SetHiddenLyricLines(L: Plua_State): integer; cdecl;
var
  Hidden: TLyricLineMask;
  Count, I: integer;
  Index: lua_Number;
begin
  Result := 0;
  if not Assigned(ScreenSing) or not Assigned(CurrentSong) then Exit;
  if not ScreenSing.PreparingLyrics and (not Assigned(Display.CurrentScreen) or
    (Display.CurrentScreen^ <> ScreenSing) or not ScreenSing.ShowFinish or ScreenSing.FadeOut) then Exit;
  if lua_isnil(L, 1) then
  begin
    ScreenSing.SetHiddenLyricLines(nil);
    Exit;
  end;
  if not lua_istable(L, 1) or (Length(CurrentSong.Tracks) = 0) then Exit;
  if lua_objlen(L, 1) > Length(CurrentSong.Tracks[0].Lines) then Exit;
  Count := lua_objlen(L, 1);
  if Count > 0 then SetLength(Hidden, Length(CurrentSong.Tracks[0].Lines));
  for I := 1 to Count do
  begin
    lua_rawgeti(L, 1, I);
    if lua_type(L, -1) <> LUA_TNUMBER then Exit;
    Index := lua_tonumber(L, -1);
    if not ((Index >= 1) and (Index <= Length(Hidden))) then Exit;
    if Index <> Trunc(Index) then Exit;
    Hidden[Trunc(Index) - 1] := true;
    lua_pop(L, 1);
  end;
  ScreenSing.SetHiddenLyricLines(Hidden);
end;

{ returns a table with following structure:
    t[1..playercount] = score of player i }
function ULuaScreenSing_GetScores(L: Plua_State): Integer; cdecl;
  var
    Top: Integer;
    I: Integer;
begin
  Result := 1;

  // pop arguments
  Top := lua_getTop(L);
  if (Top > 0) then
    lua_pop(L, Top);

  // create table
  lua_createtable(L, Length(Player), 0);

  // fill w/ values
  for I := 0 to High(Player) do
  begin
    lua_pushInteger(L, I + 1);
    lua_pushInteger(L, Player[I].ScoreTotalInt);

    lua_settable(L, -3);
  end;

  // leave table on stack, it is our result
end;

{ returns a table with following structure:
    t[1..playercount] = rating of player i range: [0..1] }
function ULuaScreenSing_GetRating(L: Plua_State): Integer; cdecl;
  var
    Top: Integer;
    I: Integer;
begin
  Result := 1;

  // pop arguments
  Top := lua_getTop(L);
  if (Top > 0) then
    lua_pop(L, Top);

  // create table
  lua_createtable(L, Length(Player), 0);

  // fill w/ values
  for I := 0 to High(ScreenSing.Scores.Players) do
  begin
    lua_pushInteger(L, I + 1);
    lua_pushNumber(L, ScreenSing.Scores.Players[I].RBPos);

    lua_settable(L, -3);
  end;

  // leave table on stack, it is our result
end;

{ ScreenSing.GetBPM - no arguments
  returns the beats per minutes of the current song in quarts }
function ULuaScreenSing_GetBPM(L: Plua_State): Integer; cdecl;
begin
  lua_ClearStack(L);
  Result := 1;

  if (CurrentSong = nil) or (CurrentSong.BPM < MIN_BPM) or (Display.CurrentScreen <> @ScreenSing) then
    lua_PushNumber(L, 0) // in case of error
  else
    lua_PushNumber(L, CurrentSong.BPM);
end;

{ ScreenSing.BeatsToSeconds(Beats: float)
  returns the time in seconds that the given number of beats (in quarts) last }
function ULuaScreenSing_BeatsToSeconds(L: Plua_State): Integer; cdecl;
begin
  Result := 1;

  if (CurrentSong = nil) or (CurrentSong.BPM < MIN_BPM) or (Display.CurrentScreen <> @ScreenSing) then
    lua_PushNumber(L, 0) // in case of error
  else
    lua_PushNumber(L, luaL_CheckNumber(L, 1) * 60 / CurrentSong.BPM);
end;

{ ScreenSing.BeatsToSeconds(Seconds: float)
  returns the Beats in quarts that the given seconds last }
function ULuaScreenSing_SecondsToBeats(L: Plua_State): Integer; cdecl;
begin
  Result := 1;

  if (CurrentSong = nil) or (CurrentSong.BPM < MIN_BPM) or (Display.CurrentScreen <> @ScreenSing) then
    lua_PushNumber(L, 0)
  else
    lua_PushNumber(L, luaL_CheckNumber(L, 1) * CurrentSong.BPM / 60);
end;

{ ScreenSing.GetBeat() - returns current beat of lyricstate (in quarts) }
function ULuaScreenSing_GetBeat(L: Plua_State): Integer; cdecl;
var top: Integer;
begin
  //remove arguments (if any)
  top := lua_gettop(L);

  if (top > 0) then
    lua_pop(L, top);

  //push result
  lua_pushnumber(L, LyricsState.MidBeat);
  Result := 1; //one result
end;

{ returns a table with following structure:
    t[1..playercount] = rect of players ScoreBG: table(x, y, w, h) }
function ULuaScreenSing_GetScoreBGRect(L: Plua_State): Integer; cdecl;
  var
    Top: Integer;
    I: Integer;
begin
  Result := 1;

  // pop arguments
  Top := lua_getTop(L);
  if (Top > 0) then
    lua_pop(L, Top);

  // create table
  lua_createtable(L, Length(ScreenSing.Scores.Players), 0);

  // fill w/ values
  for I := 0 to High(ScreenSing.Scores.Players) do
  begin
    lua_pushInteger(L, I + 1);

    if (ScreenSing.Scores.Players[I].Position = High(Byte)) then
      // player has no position, prevent crash by pushing nil
      lua_pushNil(L)
    else
      with ScreenSing.Scores.Positions[ScreenSing.Scores.Players[I].Position] do
        lua_PushRect(L, BGX, BGY, BGW, BGH);


    lua_settable(L, -3);
  end;

  // leave table on stack, it is our result
end;

{ returns a table with following structure:
    t[1..playercount] = rect of players rating bar: table(x, y, w, h) }
function ULuaScreenSing_GetRBRect(L: Plua_State): Integer; cdecl;
  var
    Top: Integer;
    I: Integer;
begin
  Result := 1;

  // pop arguments
  Top := lua_getTop(L);
  if (Top > 0) then
    lua_pop(L, Top);

  // create table
  lua_createtable(L, Length(ScreenSing.Scores.Players), 0);

  // fill w/ values
  for I := 0 to High(ScreenSing.Scores.Players) do
  begin
    lua_pushInteger(L, I + 1);

    if (ScreenSing.Scores.Players[I].Position = High(Byte)) then
      // player has no position, prevent crash by pushing nil
      lua_pushNil(L)
    else
      with ScreenSing.Scores.Positions[ScreenSing.Scores.Players[I].Position] do
        lua_PushRect(L, RBX, RBY, RBW, RBH);


    lua_settable(L, -3);
  end;

  // leave table on stack, it is our result
end;

{ finishes current song, if sing screen is not shown it will raise
  an error }
function ULuaScreenSing_Finish(L: Plua_State): Integer; cdecl;
  var Top: Integer;
begin
  Result := 0;

  // pop arguments
  Top := lua_getTop(L);
  if (Top > 0) then
    lua_pop(L, Top);

  if (Display.CurrentScreen^ = ScreenSing) then
  begin
    ScreenSing.EndSong;
  end
  else
    LuaL_error(L, 'Usdx.ScreenSing.Finish is called, but sing screen is not shown.');
end;

{ ScreenSing.GetSettings - no arguments
  returns a table filled with the data of TScreenSing }
function ULuaScreenSing_GetSettings(L: Plua_State): Integer; cdecl;
  var Top: Integer;
  var I: Integer;
  var NotesVisibleAsInt: integer;
begin
  NotesVisibleAsInt := 0;
  for I := 0 to high(ScreenSing.Settings.NotesVisible) do begin
    if (ScreenSing.Settings.NotesVisible[I]) then begin
      NotesVisibleAsInt := NotesVisibleAsInt + (2 ** I);
    end;
  end;

  // pop arguments
  Top := lua_getTop(L);
  if (Top > 0) then
    lua_pop(L, Top);

  lua_createtable(L, 0, 3);

  //fill table w/ info
  lua_pushBoolean(L, ScreenSing.Settings.LyricsVisible);
  lua_setField(L, -2, 'LyricsVisible');

  lua_pushBinInt(L, NotesVisibleAsInt);
  lua_setField(L, -2, 'NotesVisible');

  lua_pushBinInt(L, ScreenSing.Settings.PlayerEnabled);
  lua_setField(L, -2, 'PlayerEnabled');

  lua_pushBoolean(L, ScreenSing.Settings.SoundEnabled);
  lua_setField(L, -2, 'SoundEnabled');

  Result := 1;
end;

{ ScreenSing.SetSettings - arguments: Table
  sets all attributes of TScreenSing.Settings that are
  unequal to nil in Table }
function ULuaScreenSing_SetSettings(L: Plua_State): Integer; cdecl;
  var
    Key: String;
    I, NotesVisibleAsInt: integer;
begin
  Result := 0;
  NotesVisibleAsInt := 0;

  // check for table on stack
  luaL_checkType(L, 1, LUA_TTABLE);

  // go through table elements
  lua_pushNil(L);
  while (lua_Next(L, 1) <> 0) do
  begin
    Key := lowercase(lua_ToString(L, -2));

    if (Key = 'lyricsvisible') and (lua_isBoolean(L, -1)) then
      ScreenSing.settings.LyricsVisible := lua_toBoolean(L, -1)
    else if (Key = 'notesvisible') and (lua_isTable(L, -1)) then begin
      NotesVisibleAsInt := lua_toBinInt(L, -1);
      for I := 0 to high(ScreenSing.settings.NotesVisible) do begin
        ScreenSing.settings.NotesVisible[I] := NotesVisibleAsInt and (1 shl I) <> 0;
      end;
    end else if (Key = 'playerenabled') and (lua_isTable(L, -1)) then
      ScreenSing.settings.PlayerEnabled := lua_toBinInt(L, -1)
    else if (Key = 'soundenabled') and (lua_isBoolean(L, -1)) then
      ScreenSing.settings.SoundEnabled := lua_toBoolean(L, -1);

    // pop value from stack so key is on top
    lua_pop(L, 1);
  end;

  // clear stack from table
  lua_pop(L, lua_gettop(L));

  ScreenSing.ApplySettings;
end;

{ ScreenSing.GetSongLines - no arguments
  returns a table filled with lines of the loaded song or
  nil if no song is loaded (singscreen is not displayed)
  structure of returned table:
    array [1.."count of lines"]
     \
     | Start, End: integer - first beat and exclusive end beat
     | StartSeconds, EndSeconds: number - same positions on the song clock
     | Scored: boolean - the line contains notes worth points
     | Lyric: string  - full lyric of the line
     | Notes: array [1.."count notes of this line"]
     \
      | Start: integer    - beat the note starts at
      | Length: integer   - length in beats
      | Tone: integer     - pitch that has to be sung, full range
      | NoteType: integer - 0 freestyle, 1 normal, 2 golden, 3 rap, 4 golden rap
      | Text: string      - text of this fragment }
procedure PushSongLines(L: Plua_State; Track: integer);
  var
    I, J, LineEndBeat: Integer;
begin
  if Assigned(CurrentSong) and (Track >= 0) and (Track < Length(CurrentSong.Tracks)) then
  begin
    lua_ClearStack(L);

    if not lua_CheckStack(L, 7) then
      luaL_Error(L, PChar('can''t allocate enough stack space in ULuaScreenSing_GetSongLines'));

    // lines array table
    lua_CreateTable(L, Length(CurrentSong.Tracks[Track].Lines), 0);

    for I := 0 to High(CurrentSong.Tracks[Track].Lines) do
    with CurrentSong.Tracks[Track].Lines[I] do
    begin
      lua_pushInteger(L, I+1);

      // line struct table
      lua_CreateTable(L, 0, 7);

      // line start
      lua_PushInteger(L, StartBeat);
      lua_SetField(L, -2, PChar('Start'));

      LineEndBeat := StartBeat;
      for J := 0 to High(Notes) do
        LineEndBeat := Max(LineEndBeat, Notes[J].StartBeat + Notes[J].Duration);
      lua_pushinteger(L, LineEndBeat);
      lua_setfield(L, -2, 'End');
      lua_pushnumber(L, GetTimeFromBeat(StartBeat));
      lua_setfield(L, -2, 'StartSeconds');
      lua_pushnumber(L, GetTimeFromBeat(LineEndBeat));
      lua_setfield(L, -2, 'EndSeconds');
      lua_pushboolean(L, ScoreValue > 0);
      lua_setfield(L, -2, 'Scored');

      // line lyric
      lua_PushString(L, PChar(Lyric));
      lua_SetField(L, -2, PChar('Lyric'));

      //line notes array table
      lua_CreateTable(L, Length(Notes), 0);

      for J := 0 to High(Notes) do
      begin
        lua_PushInteger(L, J + 1);

        // note struct table
        lua_CreateTable(L, 0, 7);
        lua_pushnumber(L, GetTimeFromBeat(Notes[J].StartBeat));
        lua_setfield(L, -2, 'StartSeconds');
        lua_pushnumber(L, GetTimeFromBeat(Notes[J].StartBeat + Notes[J].Duration));
        lua_setfield(L, -2, 'EndSeconds');

        // Notes[J+1].Start
        lua_PushInteger(L, Notes[J].StartBeat);
        lua_SetField(L, -2, PChar('Start'));

        // Notes[J+1].Length
        lua_PushInteger(L, Notes[J].Duration);
        lua_SetField(L, -2, PChar('Length'));

        // Notes[J+1].Tone
        lua_PushInteger(L, Notes[J].Tone);
        lua_SetField(L, -2, PChar('Tone'));

        // Notes[J+1].NoteType
        lua_PushInteger(L, Integer(Notes[J].NoteType));
        lua_SetField(L, -2, PChar('NoteType'));

        // Notes[J+1].Text
        lua_PushString(L, PChar(Notes[J].Text));
        lua_SetField(L, -2, PChar('Text'));

        lua_SetTable(L, -3);
      end;

      lua_SetField(L, -2, PChar('Notes'));

      // save line to array table
      lua_setTable(L, -3);
    end;
  end
  else
  begin
    lua_ClearStack(L);
    lua_pushNil(L);
  end;
end;

function ULuaScreenSing_GetSongLines(L: Plua_State): Integer; cdecl;
begin
  PushSongLines(L, 0);
  Result := 1;
end;

{ During singing, return the chart and its one-based track for this singer slot. }
function ULuaScreenSing_GetSingerSongLines(L: Plua_State): Integer; cdecl;
var
  Slot, Track: integer;
  SlotNumber: lua_Number;
begin
  Result := 0;
  if not Assigned(ScreenSing) or not ScreenSing.ShowFinish or not Assigned(CurrentSong) or
     (lua_type(L, 1) <> LUA_TNUMBER) then Exit;
  SlotNumber := lua_tonumber(L, 1);
  if not ((SlotNumber >= 1) and (SlotNumber <= Length(Player))) then Exit;
  Slot := Trunc(SlotNumber);
  if Slot <> SlotNumber then Exit;
  Track := Player[Slot - 1].Track;
  if (Track < 0) or (Track >= Length(CurrentSong.Tracks)) then Exit;
  PushSongLines(L, Track);
  lua_pushinteger(L, Track + 1);
  Result := 2;
end;

finalization
  ChoirAnalysis.Free;

end.
