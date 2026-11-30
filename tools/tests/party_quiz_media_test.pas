program PartyQuizMediaTest;

{$MODE Delphi}{$H+}

uses
  SysUtils, UMusic, UPartyQuizMedia, ULua, ULuaUsdx;

var
  Tracks: array[0..1] of TLines;
  Track, FirstBeat, Offset: integer;
  State: Plua_State;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

begin
  SetLength(Tracks[0].Lines, 1);
  SetLength(Tracks[0].Lines[0].Notes, 2);
  Tracks[0].Lines[0].Notes[0].NoteType := ntFreestyle;
  Tracks[0].Lines[0].Notes[0].Duration := 40;
  Tracks[0].Lines[0].Notes[1].NoteType := ntNormal;
  Check(not FindQuizMelody(Tracks, Track, FirstBeat, Offset), 'Ignore freestyle and zero-length notes');
  Tracks[0].Lines[0].Notes[1].StartBeat := 20;
  Tracks[0].Lines[0].Notes[1].Duration := 4;
  Tracks[1] := Default(TLines);
  SetLength(Tracks[1].Lines, 1);
  SetLength(Tracks[1].Lines[0].Notes, 1);
  Tracks[1].Lines[0].Notes[0].NoteType := ntGolden;
  Tracks[1].Lines[0].Notes[0].StartBeat := 14;
  Tracks[1].Lines[0].Notes[0].Duration := 4;
  Check(FindQuizMelody(Tracks, Track, FirstBeat, Offset) and (Track = 1) and (FirstBeat = 14),
    'Use the first sung pitched note even when it is on a second track');

  Check(QuizVideoCropScale(1, 0, false, false, false) = 0, 'Missing video stays hidden');
  Check(QuizVideoCropScale(1, 0, false, true, true) = 0, 'Skip prevents immediate clue video');
  Check(QuizVideoCropScale(0, 5000, true, true, true) = 0, 'Skip also prevents video during reveal');
  Check(QuizVideoCropScale(0, 5000, false, false, true) = 0, 'Default holds video for the reveal');
  Check(QuizVideoCropScale(0, 0, true, false, true) = 1, 'Default reveals full frame');
  Check(QuizVideoCropScale(2, 29999, false, false, true) = 0, 'Final-phase video waits');
  Check(QuizVideoCropScale(2, 30000, false, false, true) = 1, 'Final-phase video opens at 30 seconds');
  Check(Abs(QuizVideoCropScale(1, 0, false, false, true) - 0.2) < 1e-10, 'Zoom starts at 5x');
  Check(QuizVideoCropScale(1, 30000, false, false, true) = 1, 'Zoom finishes at the full frame');

  State := luaL_newstate;
  Check(Assigned(State), 'Open Lua');
  try
    luaL_openlibs(State);
    lua_createtable(State, 0, 1);
    lua_pushcfunction(State, @ULuaUsdx_Transliterate);
    lua_setfield(State, -2, 'Transliterate');
    lua_setglobal(State, 'Usdx');
    Check(luaL_dostring(State, 'Usdx.LoadPluginModule = function(name) ' +
      'return assert(loadfile("game/plugins/" .. name .. ".lua"))() end') = 0,
      'Install native library transliteration and fixture module loading');
    if luaL_dofile(State, 'test/test-party-guess-song.lua') <> 0 then
      raise Exception.Create(lua_tostring(State, -1));
  finally
    lua_close(State);
  end;
  WriteLn('PASS: quiz melody selection, video policy and native accent/deadline scoring.');
end.
