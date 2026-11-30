program PartyHighscorePolicyTest;
{$mode objfpc}{$H+}
uses SysUtils, UIni, ULua, ULuaParty, UParty;
var Info: TParty_ModeInfo; Rounds: ARounds; Team: integer;
procedure Check(Value: boolean; const Message_: string);
begin
  if not Value then raise Exception.Create(Message_);
end;

procedure CheckFrozenRoster;
var
  Lua: Plua_State;
  Quiz: TParty_ModeInfo;
  QuizRounds: ARounds;
  Audience: TPartyAudienceTargets;
  Points: integer;
begin
  // Quiz mode does not require audio hardware or a connected phone room.
  Party.Clear;
  Party.DefaultModeInfo(Quiz);
  Quiz.Name := 'RosterFixture';
  Quiz.PrivateQuiz := true;
  Check(Party.RegisterMode(Quiz), 'Register roster fixture');
  Party.AddTeam('First team');
  Party.AddPlayer(0, 'Local singer', 'physical-participant', false);
  Party.AddPlayer(0, 'Phone singer', 'phone-participant', true);
  Party.AddTeam('Second team');
  Party.AddPlayer(1, 'Other singer');
  SetLength(QuizRounds, 2);
  QuizRounds[0] := High(Party.Modes);
  QuizRounds[1] := QuizRounds[0];
  Check(Party.StartGame(QuizRounds), 'Start roster fixture');
  Lua := luaL_newstate;
  try
    lua_register(Lua, 'SetTeams', @ULuaParty_SetTeams);
    Check(luaL_dostring(Lua, 'return SetTeams({[0] = {CurrentPlayer = 1}})') = 0,
      'Run pre-play legacy setter');
    Check(lua_toboolean(Lua, -1) and (Party.CurrentSingerName(0) = 'Phone singer') and
      (Party.TeamSingerPhoneId(0) = 'phone-participant'), 'Resolve phone singer from updated roster');
    Party.LockRoundRoster;
    Check(luaL_dostring(Lua, 'return SetTeams({[0] = {CurrentPlayer = 0, Name = "Renamed team",' +
      ' Players = {[1] = {Name = "Renamed singer"}}}})') = 0,
      'Run locked legacy setter');
    Check(not lua_toboolean(Lua, -1), 'Reject change to active singer during playback');
    Check((Party.RoundTeams[0].Name = 'First team') and (Party.CurrentSingerName(0) = 'Phone singer'),
      'Preserve team and singer names during playback');
    Audience := Party.AudienceCueTargets;
    Check((Length(Audience) = 1) and (Audience[0] = 'physical-participant'),
      'Exclude the active singer from the audience cue');
  finally
    lua_close(Lua);
  end;
  Check(Party.CompleteQuizRound(0, [10, 0]), 'Complete frozen round');
  Points := Party.CurrentRoundPoints(0);
  Check((Points > 0) and (Party.Teams[0].Score = Points), 'Commit quiz points once');
  Check(not Party.CompleteQuizRound(0, [0, 10]) and (Party.Teams[0].Score = Points),
    'Ignore duplicate quiz completion');
  Party.Teams[0].Players[1].TimesPlayed := 1;
  Check(Party.NextRound = 1, 'Advance to the next roster');
  Check((Party.RoundTeams[0].Name = 'Renamed team') and (Party.RoundTeams[0].Players[1].Name = 'Renamed singer'),
    'Apply lobby name edits to the next round');
  Check(Party.LocalTeamSingerSlot(0) and (Party.TeamSingerParticipantId(0) = 'physical-participant') and
    (Party.TeamSingerPhoneId(0) = ''), 'Keep phone ownership separate from physical participant identity');
  Check(Party.Rounds[0].Teams[0].Name = 'First team', 'Keep completed roster after advancing');
end;

begin
  Ini := TIni.Create;
  Party := TPartyGame.Create;
  try
    Party.DefaultModeInfo(Info);
    Info.Name := 'Duel'; Party.RegisterMode(Info);
    Info.Name := 'CustomFullSong'; Party.RegisterMode(Info);
    Info.Name := 'SharedSingers'; Info.PlayerCount := 2; Party.RegisterMode(Info);
    for Team := 0 to 1 do
    begin
      Party.AddTeam('Team ' + IntToStr(Team));
      Party.AddPlayer(Team, 'Singer ' + IntToStr(Team));
    end;
    SetLength(Rounds, 1); Rounds[0] := 0;
    Check(Party.StartGame(Rounds), 'Start test round');
    Ini.PartyHighscores := 0;
    Check(not Party.LocalHighscoresEnabled, 'Nothing must save no Party scores');
    Ini.PartyHighscores := 1;
    Check(Party.LocalHighscoresEnabled, 'Regular Duel must be eligible');
    Party.Rounds[0].Mode := 1;
    Check(not Party.LocalHighscoresEnabled, 'Duels-only must reject other modes');
    Ini.PartyHighscores := 2;
    Check(Party.LocalHighscoresEnabled, 'Full songs need no plugin opt-in');
    Check(Party.CurrentSingerName(0) = 'Singer 0', 'Credit the actual singer');
    Party.Rounds[0].Mode := 2;
    Check(not Party.LocalHighscoresEnabled, 'Shared singers are not individual scores');
    Party.Rounds[0].Mode := -1;
    Check(not Party.LocalHighscoresEnabled, 'Invalid mode must not save');
    Party.Clear;
    Check(not Party.LocalHighscoresEnabled, 'Inactive Party must not save');
    Party.DefaultModeInfo(Info);
    Info.Name := 'SharedCableRound';
    SetLength(Info.Options, 1);
    Info.Options[0].Key := 'pass_mic';
    SetLength(Info.Options[0].Values, 1);
    Info.Options[0].Values[0] := 1;
    Info.Options[0].DefaultValue := 1;
    Check(Party.RegisterMode(Info), 'Register shared cable mode');
    for Team := 0 to 1 do
    begin
      Party.AddTeam('Cable team ' + IntToStr(Team));
      Party.AddPlayer(Team, 'Local singer ' + IntToStr(Team));
    end;
    Party.AddPlayer(0, 'Phone singer', 'participant-phone', true);
    Rounds[0] := High(Party.Modes);
    Check(Party.StartGame(Rounds), 'Start shared cable preflight');
    Check(not Party.LocalHighscoresEnabled, 'Shared cable must not credit one singer');
    Check(Party.RoundBlockReason = 'PARTY_PASS_MIC_PHONE_BOUND',
      'Inactive phone singer must block shared cable preflight before any assignment');
    CheckFrozenRoster;
    WriteLn('PASS: three Party highscore policies, custom modes and singer identity');
  finally
    Party.Free; Party := nil;
    Ini.Free; Ini := nil;
  end;
end.
