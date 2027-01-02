program PartyHighscorePolicyTest;
{$mode objfpc}{$H+}
uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, IniFiles, UPath, UDataBase, ULog, USong, USongs, UPlaylist, UPartySongPool, ULanguage, UIni, UPartyConfiguredRules, UPartyOptions, UParty, URemoteMicSlots,
  UDisplay, UGraphic, UScreenSong, UMain, URemoteControl;
var Info: TParty_ModeInfo; Rounds: ARounds; Team: integer;
procedure Check(Value: boolean; const Message_: string);
begin
  if not Value then raise Exception.Create(Message_);
end;

procedure CheckJokerHistory;
var
  DB: TDataBaseSystem;
  Chart: TSong;
  FileName: string;
begin
  Log := TLog.Create;
  DB := TDataBaseSystem.Create;
  Chart := TSong.Create;
  FileName := GetTempFileName(GetTempDir, 'jkr');
  try
    Chart.Artist := 'A''s';
    Chart.Title := 'B';
    Check(not DB.HasNoSoloScore(Chart, ['Jo']), 'Missing database is not proof of no score');
    DB.Init(Path(UTF8String(FileName)));
    Check(DB.HasNoSoloScore(Chart, ['Jo']), 'New singer skips free');
    Check(not DB.HasNoSoloScore(Chart, [' ']), 'Unknown singer cannot claim a free skip');
    DB.AddScore(Chart, 0, 2, 3, 'Jo', 6000);
    Check(DB.HasNoSoloScore(Chart, ['Jo']), 'A group score is not a singer score');
    DB.AddScore(Chart, 1, 2, 2, 'Jo', 3000);
    Check(not DB.HasNoSoloScore(Chart, ['Kim', ' JO ']), 'Match an active singer on any part');
    Check(DB.HasNoSoloScore(Chart, ['Kim']), 'Ignore inactive teammates');
    Chart.Title := 'C';
    Check(DB.HasNoSoloScore(Chart, ['Jo']), 'Different song by the same artist');
  finally
    DB.Free;
    Chart.Free;
    FreeAndNil(Log);
    DeleteFile(FileName);
  end;
end;

procedure CheckPartyDefaults;
var
  Settings: TIniFile;
  Schema, Pool: TPartyModeOptions;
  Board, Limits: TPartyOptionValues;
  I, Lyrics: integer;
  Game: TPartyGame;
  HasPhone: boolean;
  FileName: string;
begin
  FileName := GetTempFileName(GetTempDir, 'pry');
  Ini.Filename := Path(UTF8String(FileName));
  try
    Game := TPartyGame.Create;
    try
      Game.RegisterStockPresets;
      Schema := Game.FormationOptions;
    finally
      Game.Free;
    end;
    HasPhone := false;
    Pool := RandomPartySchema(Schema);
    Lyrics := -1;
    for I := 0 to High(Schema) do
    begin
      if Schema[I].Key = 'hide_lyrics' then Lyrics := I;
      if Schema[I].Key = 'guess_song_phone' then HasPhone := true;
    end;
    Settings := TIniFile.Create(FileName);
    try
      Settings.WriteInteger('PartyRandomOptions', 'hide_lyrics', 40);
      Settings.WriteInteger('PartyRandomOptions', 'max_target', 6000);
    finally
      Settings.Free;
    end;
    Check(HasPhone, 'Missing stock phone option');
    Check(Lyrics >= 0, 'Missing lyrics setting');
    Check(not Ini.PartyCanEdit('hide_lyrics'), 'Party settings start hidden');
    Ini.PartyEditable := 'min_target,hide_lyrics,audience_reactions';
    Check(Ini.PartyCanEdit(PartyOptionGroup(Pool, 1)), 'Target bounds are a single permission');
    Check(Ini.PartyCanEdit(PartyOptionGroup(Pool, Lyrics + 1)), 'Coverage follows probability');
    Check(not Ini.PartyCanEdit('lyrics'), 'No partial key matches');
    Ini.PartyEditable := '';
    Limits := Ini.LoadPartyRandomOptions(Pool);
    Check((Limits[Lyrics] = 100) and (Limits[1] = 10000), 'Random ignores obsolete settings');
    Board := Ini.LoadPartyRandomOptions(Schema, true);
    Check(Board[Lyrics] = 0, 'Board ignores obsolete settings');
    Board[Lyrics] := 40;
    Ini.SavePartyRandomOptions(Schema, Board, true);
    Limits := Ini.LoadPartyRandomOptions(Pool);
    Check(Limits[Lyrics] = 100, 'Changing the board before saving Random cannot change Random');
    Settings := TIniFile.Create(FileName);
    try
      Settings.WriteInteger('PartyRandomPool', 'hide_lyrics', 40);
    finally
      Settings.Free;
    end;
    Limits := Ini.LoadPartyRandomOptions(Pool);
    Check((Limits[Lyrics] = 40) and (Limits[Lyrics + 1] = Pool[Lyrics + 1].DefaultValue),
      'Missing coverage uses its own default');
    Ini.SavePartyRandomOptions(Schema, ResolvePartyOptions(Schema, nil));
    Limits := Ini.LoadPartyRandomOptions(Pool);
    Board := Ini.LoadPartyRandomOptions(Schema, true);
    Check((Limits[Lyrics] = 0) and (Board[Lyrics] = 40), 'Explicit Off and board rules survive separately');
  finally
    Ini.Filename := nil;
    DeleteFile(FileName);
  end;
end;

procedure CheckRemotePlaylistGuard;
  procedure CheckBlocked(const Reason: string);
  begin
    Check(not DispatchRemoteCommand(rccPlaylistAddSelected, '', 0, -1), 'Add blocked in ' + Reason);
    Check(not DispatchRemoteCommand(rccPlaylistRemoveSelected, '', 0, -1), 'Remove blocked in ' + Reason);
  end;
begin
  Display := TDisplay(TDisplay.NewInstance);
  ScreenSong := TScreenSong(TScreenSong.NewInstance);
  try
    Display.CurrentScreen := @ScreenSong;
    SetLength(PlaylistMan.Playlists, 1);
    SetLength(PlaylistMan.Playlists[0].Items, 1);
    PlaylistMan.Playlists[0].Items[0].SongID := 0;
    CatSongs.Song[0].Visible := true;
    Party.bPartyGame := true;
    ScreenSong.SelectingPartySongs := true;
    CheckBlocked('Party setup');
    ScreenSong.SelectingPartySongs := false;
    Party.bPartyGame := false;
    CatSongs.Song[0].Main := true;
    CheckBlocked('a folder');
    CatSongs.Song[0].Main := false;
    CatSongs.Song[0].Visible := false;
    CheckBlocked('an empty search');
    Check(Length(PlaylistMan.Playlists[0].Items) = 1, 'Blocked edits leave the playlist intact');
  finally
    PlaylistMan.Playlists := nil;
    ScreenSong.FreeInstance;
    ScreenSong := nil;
    Display.FreeInstance;
    Display := nil;
  end;
end;

procedure CheckVoicePool;
var
  Chart, Match: TSong;
  Draw: TPartySongPool;
  Reason: UTF8String;
begin
  PlaylistMan := TPlaylistManager(TPlaylistManager.NewInstance);
  CatSongs := TCatSongs.Create;
  Chart := TSong.Create;
  Match := TSong.Create;
  Draw := TPartySongPool.Create;
  Party := TPartyGame.Create;
  try
    Check(not MedleyReplaced([Chart, Match], [Match, Chart]), 'Shuffling a medley costs no joker');
    Check(not MedleyReplaced([Chart, Match], [Chart, Match]), 'Repeating a medley costs no joker');
    Check(MedleyReplaced([Chart], [Match]), 'Drawing a new song costs a joker');
    Chart.Path := Path(UTF8String(ExtractFilePath(ParamStr(0))));
    Chart.Audio := Path(UTF8String(ExtractFileName(ParamStr(0))));
    SetLength(CatSongs.Song, 1);
    CatSongs.Song[0] := Chart;
    CheckRemotePlaylistGuard;
    Chart.VoiceCount := 1;
    Check(not PartyPoolHasVoices(2), 'Solo-only pool cannot supply two voices');
    Chart.VoiceCount := 2;
    Check(PartyPoolHasVoices(2), 'Playable duet in pool');
    Chart.VoiceCount := 1;
    CatSongs.CatNumShow := -1;
    Chart.Visible := false;
    LimitPartySongChoice;
    Check(Chart.Visible, 'Empty joker search shows songs even with category tabs');
    SetLength(CatSongs.Song, 2);
    CatSongs.Song[1] := Match;
    Match.VoiceCount := 1;
    Match.Visible := true;
    Chart.Visible := false;
    LimitPartySongChoice;
    Check(not Chart.Visible and Match.Visible, 'Only the search result is visible in the picker');
    LimitPartySongChoice(false);
    Check(Draw.Pick(smPartyClassic, false, Reason, Match) = 0,
      'After confirming a joker, the next draw includes nonmatching songs');
    Chart.isDuet := true;
    LimitPartySongChoice(false);
    Check(not Chart.Visible, 'Clearing the joker search must keep voice restrictions');
    Chart.isDuet := false;
    Chart.VoiceCount := 2;
    Chart.Audio := nil;
    Check(not PartyPoolHasVoices(2), 'Missing audio cannot supply two voices');
  finally
    FreeAndNil(Party);
    CatSongs.Song := nil;
    Draw.Free;
    Match.Free;
    Chart.Free;
    FreeAndNil(CatSongs);
    FreeAndNil(PlaylistMan);
  end;
end;

procedure CheckRandomChoir;
var
  Game: TPartyGame;
  Mode: TParty_ModeInfo;
  Schedule: ARounds;
  Manual: TPartyRoundOptionValues;
  I, Value, Target: integer;
begin
  Game := TPartyGame.Create;
  try
    // Expose Choir without hardware and limit the draw to Choir and plain singing.
    Game.DefaultModeInfo(Mode);
    Mode.Name := Party_Formation_Mode;
    Mode.CanParty := true;
    Mode.ConfiguredKind := cpkRandom;
    Mode.Options := ConfiguredPartyOptions(cpkRandom, 2, true, true);
    Mode.SingingOptionCount := Length(Mode.Options);
    Check(Game.RegisterMode(Mode), 'Register the Choir fixture');
    SetLength(Manual, 1);
    Manual[0] := ResolvePartyOptions(Mode.Options, nil);
    for I := 0 to High(Mode.Options) do
      if Mode.Options[I].Key = 'choir' then Manual[0][I] := 2;
    Game.FormationDefaults := Copy(Manual[0]);
    for I := 0 to 1 do
    begin
      Game.AddPlayer(Game.AddTeam(IntToStr(I)), 'First');
      Game.AddPlayer(I, 'Second');
    end;
    SetLength(Schedule, 3);
    Schedule[0] := 0;
    Schedule[1] := Party_Round_Random;
    Schedule[2] := Party_Round_Random;
    Check(Game.StartGame(Schedule, Manual), 'Start local teams with Choir enabled');
    Check(not Game.Rounds[1].ConfiguredPlan.Choir and not Game.Rounds[2].ConfiguredPlan.Choir,
      'Local-only teams cannot draw Choir');
    Check(Game.RoundBlockReason = 'PARTY_CHOIR_INPUTS_UNAVAILABLE', 'Manual Choir requires phones');
    // Simulate losing the backing singers after the draw.
    Game.Rounds[0].RandomChallenge := true;
    Target := Game.Rounds[0].ConfiguredPlan.Target;
    Check((Game.RoundBlockReason = '') and Game.CurrentModeOption('choir', Value) and
      (Value = 0) and not Game.Rounds[0].ConfiguredPlan.Choir and
      (Game.Rounds[0].ConfiguredPlan.Target = Target), 'Random Choir falls back to the same race');
  finally
    Game.Free;
  end;
end;

procedure CheckRandomSchedule;
var
  Game: TPartyGame;
  Schedule: ARounds;
  I, J, Custom, Challenge, SavedTarget, Trial: integer;
  Used: set of byte;
  Limits: TPartyOptionValues;
  Manual: TPartyRoundOptionValues;
  Draft: TPartyGame;
begin
  Game := TPartyGame.Create;
  try
    Game.RegisterStockPresets;
    Custom := -1;
    for I := 0 to High(Game.Modes) do
      if Game.Modes[I].Name = Party_Formation_Mode then Custom := I;
    Check(Custom >= 0, 'Missing custom mode');
    SetLength(Schedule, 7);
    for I := 0 to High(Schedule) do Schedule[I] := Party_Round_Random;
    for Trial := 1 to 64 do
    begin
      for I := 0 to 1 do Game.AddPlayer(Game.AddTeam(IntToStr(I)), 'Singer');
      Check(Game.StartGame(Schedule), 'Start seven random rounds');
      Used := [];
      for I := 0 to High(Schedule) do
      begin
        Challenge := Game.Rounds[I].Mode;
        if Challenge = Custom then
        begin
          Check(Game.Rounds[I].ConfiguredPlan.Voices = 1, 'Future round must already be planned');
          Check(not Game.Rounds[I].ConfiguredPlan.PassMic, 'Cannot pass with one singer per team');
          for J := 0 to Game.Modes[Custom].SingingOptionCount - 1 do
            with Game.Modes[Custom].Options[J] do
              if (RandomValue <> 0) and (Game.Rounds[I].Options[J] <> DefaultValue) then
              begin
                Challenge := Length(Game.Modes) + J;
                if (Key = 'key_change') or (Key = 'speed_changes') then
                  Check(Game.Rounds[I].ConfiguredPlan.Target = 10000, 'Timed challenges use the longest allowed target');
              end;
        end;
        Check(not (Challenge in Used), 'Repeated challenge before exhausting the pool');
        Include(Used, Challenge);
      end;
      SavedTarget := Game.Rounds[1].ConfiguredPlan.Target;
      Game.Rounds[0].AlreadyPlayed := true;
      Check((Game.NextRound = 1) and (Game.Rounds[1].ConfiguredPlan.Target = SavedTarget),
        'Keep the announced target when advancing');
      Game.Clear;
    end;
    for I := 0 to 1 do Game.AddPlayer(Game.AddTeam(IntToStr(I)), 'Singer');
    Limits := ResolvePartyOptions(Game.Modes[Custom].Options, nil);
    for I := 0 to High(Limits) do
      with Game.Modes[Custom].Options[I] do
        if (Key = 'min_target') or (Key = 'max_target') then Limits[I] := 6000
        else if Key = 'guess_song' then Limits[I] := 0;
    Game.FormationDefaults := Limits;
    Schedule[High(Schedule)] := Custom;
    Check(Game.StartGame(Schedule), 'Start limited random rounds');
    for I := 0 to High(Schedule) - 1 do
      Check((Game.Rounds[I].Mode = Custom) and (Game.Rounds[I].ConfiguredPlan.Target = 6000),
        'Apply shared limits to every random row');
    Check(Game.Rounds[High(Schedule)].Options[0] = 1000, 'Manual rounds remain independent');
    Game.Clear;
    for I := 0 to 1 do
    begin
      Game.AddPlayer(Game.AddTeam(IntToStr(I)), 'First');
      Game.AddPlayer(I, 'Second');
    end;
    for I := 0 to High(Limits) do
      if Game.Modes[Custom].Options[I].Key = 'team_voices' then Limits[I] := 2
      else if Game.Modes[Custom].Options[I].Key = 'shared_lines' then Limits[I] := 1;
    Game.FormationDefaults := Limits;
    Check(Game.StartGame(Schedule), 'Plan two teams of two without assigned inputs');
    for I := 0 to High(Schedule) - 1 do
      Check((Game.Rounds[I].ConfiguredPlan.Voices = 1) and not Game.Rounds[I].ConfiguredPlan.Shared,
        'Do not draw unavailable extra input lanes');
    Game.Clear;
    // Seed future challenges explicitly, as if all four cable lanes had been
    // available at draw time. No capture hardware is needed for roster edits.
    SetLength(Manual, 4);
    SetLength(Schedule, 4);
    for I := 0 to 3 do Schedule[I] := Custom;
    for I := 0 to High(Limits) do
      if Game.Modes[Custom].Options[I].Key = 'shared_lines' then Limits[I] := 0;
    Manual[2] := Copy(Limits);
    Manual[3] := Copy(Limits);
    Manual[1] := ResolvePartyOptions(Game.Modes[Custom].Options, nil);
    for I := 0 to High(Manual[1]) do
      if Game.Modes[Custom].Options[I].Key = 'pass_mic' then Manual[1][I] := 1;
    Game.AddPlayer(Game.AddTeam('Alpha'), 'One', 'participant', false);
    Game.AddPlayer(0, 'Two');
    Game.AddPlayer(Game.AddTeam('Beta'), 'Three', 'third', true);
    Game.AddPlayer(1, 'Four');
    Check(Game.StartGame(Schedule, Manual), 'Seed future handoff and two-voice challenges');
    Check(Game.Rounds[1].ConfiguredPlan.PassMic and (Game.Rounds[2].ConfiguredPlan.Voices = 2),
      'Preserve manual challenges');
    Draft := TPartyGame.Create;
    try
      Draft.AddPlayer(Draft.AddTeam('Alpha'), 'One', 'participant', true);
      Draft.AddPlayer(0, 'Two');
      Draft.AddPlayer(Draft.AddTeam('Beta'), 'Three', 'third', true);
      Draft.AddPlayer(1, 'Four');
      Check(not Game.ApplyRoundMics(Draft.Teams), 'Protect a future explicit handoff');
      Game.Rounds[1].RandomChallenge := true;
      Check(Game.ApplyRoundMics(Draft.Teams) and not Game.Rounds[1].ConfiguredPlan.PassMic,
        'Switching to a phone adapts the future random handoff');
      Game.Rounds[0].AlreadyPlayed := true;
      SetLength(Draft.Teams[0].Players, 1);
      Game.Rounds[3].RandomChallenge := true;
      Check(Game.RemainingRoundsAllow(Draft), 'Allow departure before manual and random two-voice rounds');
      Game.ReplaceCompletedRoster(Draft.Teams);
      Check(Game.Rounds[2].ConfiguredPlan.Voices = 2, 'Do not silently edit the manual round');
      Check((Game.Rounds[3].ConfiguredPlan.Voices = 1) and (Game.Rounds[3].ConfiguredPlan.Target = 6000),
        'Adapt the random challenge and retain pool limits');
      Check(Game.NextRound = 1, 'Advance to the adapted handoff');
      Game.Rounds[1].AlreadyPlayed := true;
      Check((Game.NextRound = 2) and (Game.RoundBlockReason = 'PARTY_TEAM_VOICE_ROSTER_UNAVAILABLE') and
        Game.OfferRegularRound(false) and (Game.TeamVoiceCount = 2),
        'The host can choose whether to replace the unavailable two-voice round');
      Check(Game.OfferRegularRound(true) and (Game.TeamVoiceCount = 1),
        'Accept the fallback for this round');
    finally
      Draft.Free;
    end;
    Game.Clear;
    Game.AddTeam('Mixed');
    Game.AddPlayer(0, 'Phone', 'mobile', true);
    Game.AddPlayer(0, 'Cable A');
    Game.AddPlayer(0, 'Cable B');
    Game.AddPlayer(Game.AddTeam('Solo'), 'Cable C');
    SetLength(Schedule, 2);
    Check(Game.StartGame(Schedule, Manual), 'Start mixed roster with a race and a handoff');
    Game.Rounds[0].AlreadyPlayed := true;
    Check((Game.NextRound = 1) and Game.IsPassMicRound and (Length(Game.PassMicRoster(0)) = 2),
      'Start handoff with a physical microphone');
  finally
    Game.Free;
  end;
end;

procedure CheckStockPresets;
var
  Game: TPartyGame;
  Preset: TParty_ModeInfo;
  procedure Expect(const Name: string; Target, Cues: integer; TeamDuel: boolean = false);
  var
    Mode: TParty_ModeInfo;
    Count: integer;
  begin
    Count := 0;
    for Mode in Game.Modes do
      if Mode.Name = Name then
      begin
        Inc(Count);
        Check(Mode.CanParty and (Mode.CanNonParty <> TeamDuel) and
          (Mode.DefaultTarget = Target) and (Mode.DefaultCues = Cues) and
          (Mode.ThresholdRanking = (Target > 0)), 'Wrong stock rules for ' + Name);
        if TeamDuel then
          Check((Mode.PlayerCount and 1 = 0) and (Mode.PlayerCount and (1 shl (IMaxPlayerCount - 1)) <> 0), 'Team Duel uses the native multi-member handoff');
      end;
    Check(Count = 1, 'Expected exactly one stock preset named ' + Name);
  end;
begin
  Game := TPartyGame.Create;
  try
    Game.RegisterStockPresets;
    Expect('Duel', 0, 0);
    Expect('teamduel', 0, 0, true);
    for Preset in Game.Modes do
      Check((Preset.Name <> 'BlindLyrics') and (Preset.Name <> 'Blind') and
        (Preset.Name <> 'BlindTotal') and (Preset.Name <> '500blind') and
        (Preset.Name <> '1000blind') and (Preset.Name <> 'shortsong') and
        (Preset.Name <> 'deaf'), 'Custom rule duplicated as ' + Preset.Name);
  finally
    Game.Free;
  end;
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
  SetLength(Planned, 102);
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
  Check(Chosen = Length(Planned) div 2, 'Both enabled activities get equal turns');
  Check(Party.OfferRegularRound(true), 'Switch a preflight round to regular singing');
  Check(Party.Modes[Party.Rounds[0].Mode].Name = 'Duel', 'Use regular singing only for this round');
  Party.Clear;
end;

procedure CheckFrozenRoster;
var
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
  Party.Teams[0].NextPlayer := 1;
  Party.RefreshRoundRoster;
  Check((Party.CurrentSingerName(0) = 'Phone singer') and
    (Party.TeamSingerPhoneId(0) = 'phone-participant'), 'Resolve phone singer from updated roster');
  Party.LockRoundRoster;
  Party.Teams[0].NextPlayer := 0;
  Party.Teams[0].Name := 'Renamed team';
  Party.Teams[0].Players[1].Name := 'Renamed singer';
  Party.RefreshRoundRoster;
  Check((Party.RoundTeams[0].Name = 'First team') and (Party.CurrentSingerName(0) = 'Phone singer'),
    'Keep the playing roster frozen when the lobby roster changes');
  Party.Teams[0].NextPlayer := 1;
  Audience := Party.AudienceCueTargets;
  Check((Length(Audience) = 1) and (Audience[0] = 'physical-participant'),
    'Exclude the active singer from the audience cue');
  Check(Party.CompleteQuizRound(0, [10, 0]), 'Complete frozen round');
  Check(Party.TeamSingerParticipantId(0) = 'phone-participant',
    'Keep the performing participant ID for the post-round ballot');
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

procedure CheckQuizWithoutSingingLanes;
var
  Item: TParty_ModeInfo;
  Index: integer;
begin
  Party.Clear;
  Party.DefaultModeInfo(Item);
  Item.Name := 'Quiz without singing lanes';
  Item.PrivateQuiz := true;
  Check(Party.RegisterMode(Item), 'Register a quiz for a large room');
  for Index := 0 to LegacyPhoneMicSlots do
  begin
    Party.AddTeam('Team ' + IntToStr(Index));
    if Index = LegacyPhoneMicSlots then
      Party.AddPlayer(Index, 'Phone singer', 'phone', true)
    else
      Party.AddPlayer(Index, 'Local singer');
  end;
  Check(Party.StartGame([High(Party.Modes)]), 'Start a quiz with a phone singer beyond the legacy lane limit');
  Check(Party.RoundBlockReason = '', 'Guessing does not need a microphone lane');
  Check(Party.OfferRegularRound(true, true) and (Party.RoundBlockReason = 'PARTY_ROSTER_PHONE_LANE_UNAVAILABLE'),
    'Switching to a Duel must restore singing lane checks');
end;

procedure CheckUnavailableQuizFallback;
var
  Item: TParty_ModeInfo;
  Planned: ARounds;
  QuizMode, Points: integer;
begin
  Party.Clear;
  Party.DefaultModeInfo(Item);
  Item.Name := 'Unavailable quiz';
  Item.PrivateQuiz := true;
  Check(Party.RegisterMode(Item), 'Register the quiz fallback fixture');
  QuizMode := High(Party.Modes);
  Party.AddTeam('Alpha');
  Party.AddPlayer(0, 'First');
  Party.AddTeam('Beta');
  Party.AddPlayer(1, 'Second');
  SetLength(Planned, 3);
  Planned[0] := QuizMode;
  Planned[1] := QuizMode;
  Planned[2] := QuizMode;
  Check(Party.StartGame(Planned), 'Start the quiz fallback fixture');
  Check(Party.CompleteQuizRound(0, [20, 10]), 'Score the first round');
  Points := Party.Teams[0].Score;
  Check(Party.NextRound = 1, 'Enter the second quiz');
  Party.LockRoundRoster;
  Check(not Party.OfferRegularRound(false), 'Keep the ordinary preflight locked');
  Check(Party.OfferRegularRound(false, true) and (Party.Rounds[1].Mode = QuizMode),
    'Offer a Duel without changing an unavailable quiz until confirmed');
  Check(Party.OfferRegularRound(true, true) and (Party.Modes[Party.Rounds[1].Mode].Name = 'Duel'),
    'Replace the unavailable quiz with a playable Duel');
  Check(not Party.RoundRosterLocked and (Party.CurrentSingerName(0) = 'First') and
    (Party.Teams[0].Score = Points) and (Party.Rounds[2].Mode = QuizMode),
    'Keep the singer, previous points and next scheduled quiz');
end;

procedure CheckRosterAfterAudienceLeaves;
var
  Mode: TParty_ModeInfo;
  Planned: ARounds;
  Draft: TPartyGame;
begin
  Party.Clear;
  Party.DefaultModeInfo(Mode);
  Mode.PrivateQuiz := true;
  Mode.Name := 'Audience edit opening quiz';
  Check(Party.RegisterMode(Mode), 'Register the opening quiz');
  SetLength(Planned, 2);
  Planned[0] := High(Party.Modes);
  Party.DefaultModeInfo(Mode);
  Mode.Name := 'Scheduled Rapid Tap';
  Mode.SessionOption := 'rapid_tap';
  Mode.TeamCount := 2; // Two teams.
  Check(Party.RegisterMode(Mode), 'Register the scheduled audience activity');
  Planned[1] := High(Party.Modes);
  Party.AddTeam('Alpha');
  Party.AddPlayer(0, 'First');
  Party.AddTeam('Beta');
  Party.AddPlayer(1, 'Second');
  Check(Party.StartGame(Planned) and Party.CompleteQuizRound(0, [20, 10]),
    'Reach the results before the scheduled audience activity');
  Draft := TPartyGame.Create;
  try
    Draft.AddTeam('Alpha');
    Draft.AddPlayer(0, 'First');
    Draft.AddPlayer(0, 'Joining singer');
    Draft.AddTeam('Beta');
    Draft.AddPlayer(1, 'Second');
    Check(Party.RemainingRoundsAllow(Draft), 'An absent spectator must not prevent a compatible singer change');
    Draft.AddTeam('Gamma');
    Draft.AddPlayer(2, 'Third');
    Check(not Party.RemainingRoundsAllow(Draft), 'Still enforce team-count limits on the edited roster');
    Check((Party.NextRound = 1) and (Party.RoundBlockReason = ''), 'Play scheduled Rapid Tap without cheers');
  finally
    Draft.Free;
  end;
end;

procedure CheckRosterTeamReplacement;
var
  Item: TParty_ModeInfo;
  Planned: ARounds;
  Draft: TPartyGame;
  Standings: TPartyTeams;
  RetiredScore, RetainedScore: integer;
begin
  Party.Clear;
  Party.DefaultModeInfo(Item);
  Item.Name := 'ReplacementFixture';
  Item.PrivateQuiz := true;
  Check(Party.RegisterMode(Item), 'Register the replacement fixture');
  Party.AddTeam('Gold');
  Party.AddPlayer(0, 'Gold singer');
  Party.AddTeam('Blue');
  Party.AddPlayer(1, 'Blue singer', 'moving-phone', true);
  Party.AddTeam('Green');
  Party.AddPlayer(2, 'Green singer');
  SetLength(Planned, 2);
  Planned[0] := High(Party.Modes);
  Planned[1] := Planned[0];
  Check(Party.StartGame(Planned), 'Start with three teams');
  Check(Party.CompleteQuizRound(0, [0, 20, 10]), 'Commit the round before editing');
  RetiredScore := Party.Teams[1].Score;
  RetainedScore := Party.Teams[2].Score;
  Party.Teams[1].Players[0].TimesPlayed := 3;

  Draft := TPartyGame.Create;
  try
    Draft.AddTeam('Gold');
    Draft.AddPlayer(0, 'Gold singer');
    Draft.AddTeam('Green');
    Draft.Teams[1].FormationId := Party.Teams[2].FormationId;
    Draft.AddPlayer(1, 'Green singer');
    Draft.AddTeam('New team');
    Draft.Teams[2].FormationId := 'party-new-team';
    Draft.AddPlayer(2, 'Blue singer', 'moving-phone', true);
    Check(Party.RemainingRoundsAllow(Draft), 'Permit a compatible add/remove draft');
    Party.ReplaceCompletedRoster(Draft.Teams);
    Check((Party.Teams[1].Name = 'Green') and (Party.Teams[1].Score = RetainedScore),
      'Retain points with the stable team ID after a slot shifts');
    Check((Party.Teams[2].Score = 0) and
      (Party.Teams[2].Players[0].ParticipantId = 'moving-phone') and
      (Party.Teams[2].Players[0].TimesPlayed = 3),
      'A new team starts fresh while a moved singer retains phone identity and history');
    Draft.AddTeam('Temporary team');
    Draft.Teams[3].FormationId := 'party-temporary-team';
    Draft.AddPlayer(3, 'Temporary singer');
    Party.ReplaceCompletedRoster(Draft.Teams);
    SetLength(Draft.Teams, 3);
    Party.ReplaceCompletedRoster(Draft.Teams);
    Standings := Party.StandingsTeams;
    Check((Length(Standings) = 4) and (Standings[3].Name = 'Blue') and
      (Standings[3].Score = RetiredScore), 'Keep the retired team that appears in historical standings');
    Check(Party.NextRound = 1, 'Advance after editing the roster');
    Check((Party.Rounds[0].Teams[1].Name = 'Blue') and
      (Party.RoundTeams[1].Name = 'Green') and (Party.RoundTeams[2].Name = 'New team'),
      'Past and future rounds use their own team snapshots');
  finally
    Draft.Free;
  end;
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
    Info.Options[2].DefaultValue := 24;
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
    if Activity > 0 then Check(SongCount = 24, 'Carry a medley longer than five clips');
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
  CheckStockPresets;
  Language := TLanguage(TLanguage.NewInstance);
  try
    Party := TPartyGame.Create;
    try
      Ini.PartyJokers := -1;
      Party.AddTeam('Minimum');
      Check(Party.Teams[0].JokersLeft = 0, 'No negative joker balance');
      Ini.PartyJokers := 8;
      Party.AddTeam('Maximum');
      Check(Party.Teams[1].JokersLeft = 5, 'At most five jokers');
      Ini.PartyJokers := 3;
      Party.AddTeam('Custom');
      Check(Party.Teams[2].JokersLeft = 3, 'Respect configured joker count');
    finally
      FreeAndNil(Party);
    end;
    CheckJokerHistory;
    CheckPartyDefaults;
    CheckVoicePool;
    CheckRandomChoir;
    CheckRandomSchedule;
  finally
    FreeAndNil(Language);
  end;
  Party := TPartyGame.Create;
  try
    Party.DefaultModeInfo(Info);
    Info.Name := 'Duel'; Party.RegisterMode(Info);
    Info.Name := 'CustomFullSong'; Info.RawHighscores := true; Party.RegisterMode(Info);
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
    Check(Party.RawHighscoresEnabled, 'Recognize an opted-in raw-score mode');
    Check(Party.CurrentSingerName(0) = 'Singer 0', 'Credit the actual singer');
    Party.SetHostedHighscorePolicy(0);
    Check(not Party.LocalHighscoresEnabled and not Party.RawHighscoresEnabled,
      'Phone host can disable individual highscores');
    Party.SetHostedHighscorePolicy(1);
    Check(not Party.LocalHighscoresEnabled, 'The hosted Duels policy rejects other modes');
    Party.Rounds[0].Mode := 0;
    Check(Party.LocalHighscoresEnabled, 'The hosted Duels policy accepts a regular duel');
    Party.Rounds[0].Mode := 1;
    Party.SetHostedHighscorePolicy(2);
    Party.SetHostedHighscorePolicy(-1);
    Check(Party.LocalHighscoresEnabled and Party.RawHighscoresEnabled,
      'An absent hosted setting preserves the current individual policy');
    Check(Ini.PartyHighscores = 2, 'Hosted settings never modify desktop configuration');
    Party.Rounds[0].Mode := 2;
    Check(not Party.LocalHighscoresEnabled, 'Shared singers are not individual scores');
    Party.Rounds[0].Mode := -1;
    Check(not Party.LocalHighscoresEnabled, 'Invalid mode must not save');
    Party.Clear;
    Check(not Party.LocalHighscoresEnabled, 'Inactive Party must not save');
    CheckMixedPassMic;
    CheckFrozenRoster;
    CheckQuizWithoutSingingLanes;
    CheckUnavailableQuizFallback;
    CheckRosterTeamReplacement;
    CheckSessionDraw;
    CheckRosterAfterAudienceLeaves;
    WriteLn('PASS: three Party highscore policies, custom modes and singer identity');
  finally
    Party.Free; Party := nil;
    Ini.Free; Ini := nil;
  end;
end.
