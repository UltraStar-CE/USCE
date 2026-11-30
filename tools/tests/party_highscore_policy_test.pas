program PartyHighscorePolicyTest;
{$mode objfpc}{$H+}
uses SysUtils, UIni, UPartyOptions, ULua, ULuaParty, UParty;
var Info: TParty_ModeInfo; Rounds: ARounds; Team: integer;
procedure Check(Value: boolean; const Message_: string);
begin
  if not Value then raise Exception.Create(Message_);
end;

procedure CheckSessionDraw;
var
  Item: TParty_ModeInfo;
  Planned: ARounds;
  TeamIndex, I, Custom, Bonus, Chosen: integer;
begin
  Party.Clear;
  Party.DefaultModeInfo(Item);
  Item.Name := 'FixtureSubset';
  Item.PrivateQuiz := true;
  Item.SessionOption := 'fixture_bonus';
  SetLength(Item.Options, 1);
  Item.Options[0].Key := 'songs';
  Item.Options[0].Values := TPartyOptionValues.Create(1, 3);
  Item.Options[0].DefaultValue := 1;
  Check(Party.RegisterMode(Item), 'Register optional activity before the custom round');
  Bonus := High(Party.Modes);
  Party.DefaultModeInfo(Item);
  Item.Name := Party_Formation_Mode;
  Check(Party.RegisterMode(Item), 'Register configurable session');
  Custom := High(Party.Modes);
  Party.DefaultModeInfo(Item);
  Item.Name := 'Never selected';
  Item.SessionOption := 'disabled_activity';
  Check(Party.RegisterMode(Item), 'Register optional activity after the custom round');
  for TeamIndex := 0 to IMaxPlayerCount - 1 do
  begin
    Check(Party.AddTeam(IntToStr(TeamIndex)) = TeamIndex, 'Form every supported team');
    Party.AddPlayer(TeamIndex, 'Singer');
  end;
  SetLength(Party.FormationDefaults, 3);
  Party.FormationDefaults[1] := 3;
  Party.FormationDefaults[0] := 1;
  SetLength(Planned, 10);
  for I := 0 to High(Planned) do Planned[I] := Party_Round_Random;
  Check(Party.StartGame(Planned), 'Start configured random session');
  Chosen := 0;
  for I := 0 to High(Planned) do
    if Party.Rounds[I].Mode = Bonus then
    begin
      Inc(Chosen);
      Check(Party.Rounds[I].Options[0] = 3, 'Carry the organizer setting into the drawn activity');
    end
    else Check(Party.Rounds[I].Mode = Custom, 'Exclude disabled activities and legacy presets');
  Check(Chosen = 5, 'Both enabled activities get equal turns');
  Check(Party.OfferRegularRound(true), 'Switch a preflight round to regular singing');
  Check(Party.Modes[Party.Rounds[0].Mode].Name = 'Duel', 'Use regular singing only for this round');
  Party.Clear;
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

procedure CheckMixedPassMic;
var
  Activity, SongCount, ClipSeconds: integer;
begin
  for Activity := 0 to 2 do
  begin
    Party.Clear;
    Party.DefaultModeInfo(Info);
    Info.Name := 'PassMicFixture' + IntToStr(Activity);
    SetLength(Info.Options, 4);
    Info.Options[0].Key := 'pass_mic';
    Info.Options[0].DefaultValue := Ord(Activity = 0);
    Info.Options[1].Key := 'pass_medley';
    Info.Options[1].DefaultValue := Activity;
    Info.Options[2].Key := 'medley_songs';
    Info.Options[2].DefaultValue := 3;
    Info.Options[3].Key := 'micro_seconds';
    Info.Options[3].DefaultValue := 12;
    for Team := 0 to High(Info.Options) do
      Info.Options[Team].Values := TPartyOptionValues.Create(Info.Options[Team].DefaultValue);
    Check(Party.RegisterMode(Info), 'Register mixed mic fixture');
    Party.AddTeam('Shared cable');
    Party.AddPlayer(0, 'Cable A');
    Party.AddPlayer(0, 'Phone waiting', 'waiting-phone', true);
    Party.AddPlayer(0, 'Cable B');
    Party.AddTeam('Bound phone');
    Party.AddPlayer(1, 'Phone owner', 'active-phone', true);
    Party.AddPlayer(1, 'Cable waiting');
    Rounds[0] := High(Party.Modes);
    Check(Party.StartGame(Rounds), 'Start mixed mic fixture');
    Party.Rounds[0].Teams[0].NextPlayer := 0;
    Party.Rounds[0].Teams[1].NextPlayer := 0;
    Check(Party.IsPassMicRound, 'Recognize handoff activity');
    Check(Party.PassMedleyOptions(SongCount, ClipSeconds) = (Activity > 0), 'Use the selected medley mode');
    if Activity > 0 then Check(SongCount = 3, 'Carry the medley clip count');
    Check(not Party.LocalHighscoresEnabled, 'Shared microphone cannot credit one singer');
    Check(Length(Party.PassMicRoster(0)) = 2, 'Neither phone is added to the cable rotation');
    Check((Party.PassMicRoster(0)[0] = 'Cable A') and (Party.PassMicRoster(0)[1] = 'Cable B'),
      'Cable rotation starts with the selected singer');
    Check((Length(Party.PassMicRoster(1)) = 1) and (Party.PassMicRoster(1)[0] = 'Phone owner'),
      'The selected phone lane remains pinned');
    Check(Party.LocalTeamSingerSlot(0) and (Party.TeamSingerPhoneId(0) = ''),
      'Keep the cable lane physical');
    Check(not Party.LocalTeamSingerSlot(1) and (Party.TeamSingerPhoneId(1) = 'active-phone'),
      'Keep the assigned owner on the phone lane');
    Check(Party.RoundBlockReason = 'PARTY_ROSTER_PHONE_EXPECTED',
      'Preflight still requires the selected phone owner');
    Party.Rounds[0].Teams[1].NextPlayer := 1;
    Check(Party.RoundBlockReason = 'PARTY_PASS_MIC_CABLE_REQUIRED',
      'Inactive phone members do not block physical input configuration');
    Party.Rounds[0].Teams[0].NextPlayer := 1;
    Party.Rounds[0].Teams[1].NextPlayer := 0;
    Check(Party.RoundBlockReason = 'PARTY_PASS_MIC_NO_HANDOFF',
      'Fall back when neither selected lane can hand off');
    Check(Party.OfferRegularRound(false), 'Offer a regular round when no handoff is possible');
  end;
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
    CheckMixedPassMic;
    CheckFrozenRoster;
    CheckSessionDraw;
    WriteLn('PASS: three Party highscore policies, custom modes and singer identity');
  finally
    Party.Free; Party := nil;
    Ini.Free; Ini := nil;
  end;
end.
